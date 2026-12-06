// Sends an upload request while reporting how many bytes have gone out:
// a chunked body stream on native platforms, XMLHttpRequest's upload
// progress on web (the http package's browser client reports none).
export 'upload_send_io.dart'
    if (dart.library.js_interop) 'upload_send_web.dart';
