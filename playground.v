module main

import x.json2
import time

// --- ЯДРО (BROKER) ---
pub struct Broker {
pub mut:
    registry map[string]fn (map[string]json2.Any) !map[string]json2.Any
}

// Упрощенная регистрация: регистрируем ВСЕ методы сервиса.
// В V 0.5.x использование $if внутри дженериков может вызывать ошибки 
// компилятора (gen_node unsupported), поэтому для playground мы 
// регистрируем все методы без фильтрации по атрибутам.
pub fn (mut b Broker) register_service[T](svc T) {
    $for m in T.methods {
        handler := fn [svc] (ctx map[string]json2.Any) !map[string]json2.Any {
            return svc.$method(ctx)
        }
        action_name := '${T.name}.${m.name}'
        b.registry[action_name] = handler
        println('✅ [comptime] Registered action: ${action_name}')
    }
}

pub fn (b &Broker) call(action string, params map[string]json2.Any) !map[string]json2.Any {
    if handler := b.registry[action] {
        return handler(params)
    }
    return error('Action "${action}" not found')
}

// --- СЕРВИСЫ ---
struct MathService {}

// Методы сервиса. В этой упрощенной версии они автоматически становятся экшенами.
fn (s MathService) add(params map[string]json2.Any) !map[string]json2.Any {
    val_a := params['a'] or { return error('missing a') }
    val_b := params['b'] or { return error('missing b') }
    
    mut a := 0.0
    if val_a is f64 { a = val_a } 
    else if val_a is i64 { a = f64(val_a) } 
    else { return error('invalid type for a') }
    
    mut b := 0.0
    if val_b is f64 { b = val_b } 
    else if val_b is i64 { b = f64(val_b) } 
    else { return error('invalid type for b') }
    
    return { 'result': json2.Any(a + b) }
}

fn (s MathService) multiply(params map[string]json2.Any) !map[string]json2.Any {
    val_a := params['a'] or { return error('missing a') }
    val_b := params['b'] or { return error('missing b') }
    
    mut a := 0.0
    if val_a is f64 { a = val_a } 
    else if val_a is i64 { a = f64(val_a) } 
    else { return error('invalid type for a') }
    
    mut b := 0.0
    if val_b is f64 { b = val_b } 
    else if val_b is i64 { b = f64(val_b) } 
    else { return error('invalid type for b') }
    
    return { 'result': json2.Any(a * b) }
}

// --- ТЕСТОВАЯ СРЕДА ---
fn main() {
    println('🚀 Vanadium Playground started')
    mut broker := Broker{}
    
    // Регистрация всех методов MathService
    broker.register_service(MathService{})

    mut params := map[string]json2.Any{}
    params['a'] = json2.Any(5.0)
    params['b'] = json2.Any(7.0)

    res_add := broker.call('MathService.add', params) or { panic(err) }
    println('Add Result: ${res_add}')

    res_mul := broker.call('MathService.multiply', params) or { panic(err) }
    println('Multiply Result: ${res_mul}')

    println('--- Waiting for file changes ... ---')
    for { time.sleep(10 * time.second) }
}