import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Whether shortcuts use ⌘ instead of Ctrl (macOS and iOS, web included).
bool get appleKeys =>
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS;

/// Ctrl+[key] on Windows, Linux and Android; ⌘+[key] on Apple platforms.
SingleActivator primaryShortcut(
  LogicalKeyboardKey key, {
  bool shift = false,
  bool alt = false,
}) => SingleActivator(
  key,
  control: !appleKeys,
  meta: appleKeys,
  shift: shift,
  alt: alt,
);

/// The modifier names for this platform, for keycaps in the help dialog.
String get primaryKeyLabel => appleKeys ? '⌘' : 'Ctrl';
String get altKeyLabel => appleKeys ? '⌥' : 'Alt';
String get shiftKeyLabel => appleKeys ? '⇧' : 'Shift';
