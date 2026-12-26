// The background generator exists twice: off the thread where isolates exist
// (mobile, desktop), and on the thread on the web, where `Isolate.spawn` throws
// `Unsupported operation: _Namespace`. The web build used to take the isolate
// path anyway, the throw was swallowed, and the Generate button did nothing at
// all with no message - the worst of the three possible outcomes.
export 'background_io.dart' if (dart.library.html) 'background_web.dart';
