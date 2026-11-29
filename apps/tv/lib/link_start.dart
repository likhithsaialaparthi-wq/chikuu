// Starts the right carrier for the platform: LinkServer + UDP discovery on
// Android TV, the server relay in the TV's web browser. The web build never
// imports dart:io.
export 'link_start_native.dart' if (dart.library.js_interop) 'link_start_web.dart';
