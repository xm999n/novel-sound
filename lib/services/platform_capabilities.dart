import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'desktop_platform.dart';

bool get supportsSystemTts => !isWindowsDesktop;

const windowsSystemTtsUnavailableMessage = 'Windows 版暂不支持系统朗读，请使用智能朗读';

void requireSystemTtsSupport() {
  if (!supportsSystemTts) {
    throw PlatformException(
      code: 'unsupported_platform',
      message: windowsSystemTtsUnavailableMessage,
    );
  }
}

/// Whether the platform supports picking an entire folder for batch local book
/// import (`ACTION_OPEN_DOCUMENT_TREE` on Android, `getDirectoryPath` on desktop;
/// `file_selector_ios` does not implement `getDirectoryPath`).
bool get supportsLocalFolderImport =>
    !kIsWeb && defaultTargetPlatform != TargetPlatform.iOS;
