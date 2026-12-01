module vanadium

// Тесты порта `src/lock.js`: проверяют реальное поведение очереди,
// а не только компиляцию.

import time

// recv_within — неблокирующее ожидание значения из канала с дедлайном.
fn recv_within(ch chan int, d time.Duration) ?int {
	deadline := time.now().add(d)
	for {
		if time.now() > deadline {
			return none
		}
		mut got := 0
		mut ok := false
		select {
			x := <-ch {
				got = x
				ok = true
			}
			else {}
		}
		if ok {
			return got
		}
		time.sleep(time.millisecond)
	}
}

fn test_acquire_free_key_does_not_block() {
	mut l := new_lock()
	assert !l.is_locked('job')
	l.acquire('job')
	assert l.is_locked('job')
	l.release('job')
	assert !l.is_locked('job')
}

fn test_release_unlocked_key_is_noop() {
	mut l := new_lock()
	l.release('never-locked')
	assert !l.is_locked('never-locked')
	// Повторный release уже освобождённого ключа тоже не должен падать.
	l.acquire('k')
	l.release('k')
	l.release('k')
	assert !l.is_locked('k')
}

fn test_acquire_blocks_until_release() {
	mut l := new_lock()
	l.acquire('k')

	ch := chan int{cap: 1}
	go fn [mut l, ch] () {
		l.acquire('k')
		ch <- 1
		l.release('k')
	}()

	time.sleep(20 * time.millisecond)
	// Горутина встала в очередь и ещё не получила ключ.
	assert l.waiters_count('k') == 1
	assert recv_within(ch, 10 * time.millisecond) == none

	l.release('k')
	assert recv_within(ch, 500 * time.millisecond) or { -1 } == 1

	// После того как горутина отпустила ключ, он снова свободен.
	mut freed := false
	for _ in 0 .. 200 {
		if !l.is_locked('k') {
			freed = true
			break
		}
		time.sleep(time.millisecond)
	}
	assert freed
}

fn test_multiple_waiters_woken_one_by_one() {
	mut l := new_lock()
	l.acquire('k')

	ch := chan int{cap: 2}
	go fn [mut l, ch] () {
		l.acquire('k')
		ch <- 1
		l.release('k')
	}()
	go fn [mut l, ch] () {
		l.acquire('k')
		ch <- 2
		l.release('k')
	}()

	time.sleep(30 * time.millisecond)
	assert l.waiters_count('k') == 2

	// Первый release будит ровно одного ожидающего.
	l.release('k')
	a := recv_within(ch, 500 * time.millisecond) or { -1 }
	assert a > 0

	// Второй release — второго.
	l.release('k')
	b := recv_within(ch, 500 * time.millisecond) or { -1 }
	assert b > 0
	assert a != b
}

fn test_reacquire_after_release() {
	mut l := new_lock()
	for i in 0 .. 3 {
		l.acquire('k')
		assert l.is_locked('k'), 'итерация ${i}'
		l.release('k')
		assert !l.is_locked('k'), 'итерация ${i}'
	}
}

fn test_keys_are_independent() {
	mut l := new_lock()
	l.acquire('a')
	assert l.is_locked('a')
	assert !l.is_locked('b')
	// b свободен — acquire не должен блокировать.
	l.acquire('b')
	assert l.is_locked('b')
	l.release('a')
	assert !l.is_locked('a')
	assert l.is_locked('b')
	l.release('b')
}
