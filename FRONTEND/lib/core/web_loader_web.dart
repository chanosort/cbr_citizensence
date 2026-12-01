import 'dart:js_interop';

@JS('__csGetElapsedMs')
external JSNumber? _jsGetElapsedMs();

@JS('__csShouldSkipSplash')
external JSBoolean? _jsShouldSkipSplash();

int getWebLoaderElapsedMs() {
  try {
    return _jsGetElapsedMs()?.toDartInt ?? 0;
  } catch (_) {
    return 0;
  }
}

bool isWebSplashSkipped() {
  try {
    return _jsShouldSkipSplash()?.toDart ?? false;
  } catch (_) {
    return false;
  }
}
