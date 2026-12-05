module volfram

// Явные `str()` для структур, которые иначе получают `__v3_autostr`.
//
// V генерирует `__v3_autostr_<T>` для любой структуры без метода `str()`,
// и если у структуры есть поле `Dyn`/`map[string]Dyn`/`[]Dyn`, autostr
// рекурсивно раскрывает ВСЕ реализации `Dyn`. На этом пакете это давало
// 5 977 функций autostr, 80 МБ C и 15.6 ГБ памяти компилятора (машина
// зависала). С явными `str()` — 6.4 МБ C и 1.2 ГБ.
//
// Методы собраны в одном файле, чтобы не размазывать их по 67 файлам:
// в V метод можно объявить в любом файле того же модуля.

// str — компактное представление (без autostr).
pub fn (x &UdpDiscoveryServer) str() string {
	return 'UdpDiscoveryServer'
}

// str — компактное представление (без autostr).
pub fn (x &DiscovererBase) str() string {
	return 'DiscovererBase'
}

// str — компактное представление (без autostr).
pub fn (x &LocalDiscoverer) str() string {
	return 'LocalDiscoverer'
}

// str — компактное представление (без autostr).
pub fn (x &TcpTransporterOptions) str() string {
	return 'TcpTransporterOptions'
}

// str — компактное представление (без autostr).
pub fn (x &Endpoint) str() string {
	return 'Endpoint'
}

// str — компактное представление (без autostr).
pub fn (x &Transit) str() string {
	return 'Transit'
}

// str — компактное представление (без autostr).
pub fn (x &TcpTransporter) str() string {
	return 'TcpTransporter'
}

// str — компактное представление (без autostr).
pub fn (x &TransitPendingStream) str() string {
	return 'TransitPendingStream'
}

// str — компактное представление (без autostr).
pub fn (x &UdpBroadcasterOpts) str() string {
	return 'UdpBroadcasterOpts'
}

// str — компактное представление (без autostr).
pub fn (x &UdpBroadcaster) str() string {
	return 'UdpBroadcaster'
}

// str — компактное представление (без autostr).
pub fn (x &TcpTransportUdpListener) str() string {
	return 'TcpTransportUdpListener'
}

// str — компактное представление (без autostr).
pub fn (x &EventReporter) str() string {
	return 'EventReporter'
}

// str — компактное представление (без autostr).
pub fn (x &TransitOpts) str() string {
	return 'TransitOpts'
}

// str — компактное представление (без autostr).
pub fn (x &ConsoleLogger) str() string {
	return 'ConsoleLogger'
}

// str — компактное представление (без autostr).
pub fn (x &TransporterFake) str() string {
	return 'TransporterFake'
}

// str — компактное представление (без autostr).
pub fn (x &CallResult) str() string {
	return 'CallResult'
}

// str — компактное представление (без autostr).
pub fn (x &CallInterceptBox) str() string {
	return 'CallInterceptBox'
}

// str — компактное представление (без autostr).
pub fn (x &PingState) str() string {
	return 'PingState'
}

// str — компактное представление (без autostr).
pub fn (x &LocalTransitHooks) str() string {
	return 'LocalTransitHooks'
}

// str — компактное представление (без autostr).
pub fn (x &DiscovererToTransitHooks) str() string {
	return 'DiscovererToTransitHooks'
}

// str — компактное представление (без autostr).
pub fn (x &Undef) str() string {
	return 'Undef'
}

// str — компактное представление (без autostr).
pub fn (x &NullValue) str() string {
	return 'NullValue'
}
