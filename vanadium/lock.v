module vanadium

// Порт `src/lock.js` из MoleculerJS.
//
// В JS `acquire(key)` возвращает Promise: если ключ свободен — сразу resolved,
// иначе Promise кладётся в очередь ожидания и разрешается из `release(key)`.
// В V промисов нет, поэтому:
//   * `acquire` блокирует вызывающую горутину до освобождения ключа;
//   * `release` будит ровно одного ожидающего (FIFO), как `locked.shift()()` в JS.
//
// TTL в оригинале закомментирован (`acquire(key /*, ttl*/)`), поэтому здесь его
// тоже нет — параметр не переносится.
//
// Структура должна создаваться через `new_lock()`: в V 0.5.2 поле-ссылка
// (`mu &sync.Mutex`) обязана быть инициализирована в литерале, поэтому `Lock{}`
// не собирается. `ensure()` остаётся страховкой для нулевой карты ожидающих.

import sync

// Lock — примитив взаимного исключения по строковому ключу.
pub struct Lock {
mut:
	mu     &sync.Mutex
	locked map[string][]chan bool
}

// new_lock — конструктор (в JS — `new Lock()`).
pub fn new_lock() Lock {
	return Lock{
		mu:     sync.new_mutex()
		locked: map[string][]chan bool{}
	}
}

// ensure — ленивая инициализация полей (страховка для частично заполненной структуры).
fn (mut l Lock) ensure() {
	if isnil(l.mu) {
		l.mu = sync.new_mutex()
	}
	if isnil(l.locked) {
		l.locked = map[string][]chan bool{}
	}
}

// acquire — захватить ключ. Если ключ занят, горутина блокируется до `release`.
pub fn (mut l Lock) acquire(key string) {
	l.ensure()
	l.mu.lock()
	// Ключа нет в карте — значит, он свободен: помечаем занятым пустой очередью.
	// (В JS ровно так же: отсутствие записи == не заблокирован.)
	if key !in l.locked {
		l.locked[key] = []chan bool{}
		l.mu.unlock()
		return
	}
	// Ключ занят: встаём в очередь и ждём сигнала от release.
	ch := chan bool{cap: 1}
	mut waiters := l.locked[key]
	waiters << ch
	l.locked[key] = waiters
	l.mu.unlock()
	_ := <-ch
}

// is_locked — занят ли ключ (в JS `!!this.locked.get(key)`).
pub fn (mut l Lock) is_locked(key string) bool {
	l.ensure()
	l.mu.lock()
	defer {
		l.mu.unlock()
	}
	return key in l.locked
}

// release — освободить ключ: разбудить первого ожидающего или удалить запись.
pub fn (mut l Lock) release(key string) {
	l.ensure()
	l.mu.lock()
	if key in l.locked {
		mut waiters := l.locked[key]
		if waiters.len > 0 {
			// Передаём владение первому ожидающему (аналог locked.shift()()).
			ch := waiters[0]
			waiters.delete(0)
			l.locked[key] = waiters
			l.mu.unlock()
			ch <- true
			return
		}
		// Очередь пуста — ключ больше никем не занят.
		l.locked.delete(key)
	}
	l.mu.unlock()
}

// waiters_count — сколько горутин ждёт ключ (V-хелпер для тестов и диагностики).
pub fn (mut l Lock) waiters_count(key string) int {
	l.ensure()
	l.mu.lock()
	defer {
		l.mu.unlock()
	}
	waiters := l.locked[key] or { return 0 }
	return waiters.len
}
