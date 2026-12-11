// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Locating and loading the native library libpicam.so.

import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import 'bindings.dart';
import 'exceptions.dart';

/// File name of the native library.
const String picamLibraryName = 'libpicam.so';

/// Environment variable with the full path of the native library.
const String picamLibraryEnv = 'PICAM_LIBRARY';

String? _customPath;
String? _loadedPath;
PicamBindings? _bindings;

/// Sets the full path of `libpicam.so`, overriding the search.
///
/// Must be called before the first use of the camera in this isolate.
void setCustomLibraryPath(String path) {
  if (_bindings != null && _loadedPath != path) {
    throw PicamException(PicamErrorCode.state,
        'the native library is already loaded from $_loadedPath');
  }
  _customPath = path;
}

/// The path the native library was loaded from, loading it if necessary.
///
/// This is the bare [picamLibraryName] when the system loader found it.
String get loadedLibraryPath {
  bindings;
  return _loadedPath!;
}

/// The bindings of the loaded native library, loading it on first use.
PicamBindings get bindings => _bindings ??= _load();

/// Used by helper isolates: loads the library from the path the main isolate
/// resolved, so both use the same file.
PicamBindings bindingsFor(String path) {
  if (_bindings != null) {
    return _bindings!;
  }
  _customPath = path;
  return bindings;
}

/// Directories and files where `libpicam.so` is searched, in order.
///
/// All inputs are parameters so the search order can be unit tested.
List<String> libraryCandidates({
  String? customPath,
  required Map<String, String> environment,
  required String resolvedExecutable,
  required List<String> commandLine,
  required String workingDirectory,
  String? scriptPath,
  String? packageLibDirectory,
}) {
  final candidates = <String>[];
  void add(String path) {
    final normalized = p.normalize(path);
    if (!candidates.contains(normalized)) {
      candidates.add(normalized);
    }
  }

  // 1. explicit choices
  if (customPath != null) {
    return [customPath];
  }
  final fromEnv = environment[picamLibraryEnv];
  if (fromEnv != null && fromEnv.isNotEmpty) {
    return [fromEnv];
  }

  // 2. next to the executable: a flutter-pi bundle built with flutterpi_tool,
  //    or a program made with `dart compile exe`
  final exeDir = p.dirname(resolvedExecutable);
  add(p.join(exeDir, picamLibraryName));
  add(p.join(exeDir, 'lib', picamLibraryName));

  // 3. flutter-pi: the asset bundle directory is a command line argument,
  //    e.g. `flutter-pi --release /home/pi/my_app`
  if (p.basename(resolvedExecutable).startsWith('flutter-pi')) {
    for (final arg in commandLine.skip(1)) {
      if (arg.isEmpty || arg.startsWith('-')) {
        continue;
      }
      final dir = p.isAbsolute(arg) ? arg : p.join(workingDirectory, arg);
      add(p.join(dir, picamLibraryName));
    }
  }

  // 4. the package itself: <package>/native/build after `build_native`
  if (packageLibDirectory != null) {
    add(p.join(packageLibDirectory, '..', 'native', 'build', picamLibraryName));
  }

  // 5. a script inside a checkout of the package (example/, test/, bin/)
  if (scriptPath != null) {
    var dir = p.dirname(scriptPath);
    for (var i = 0; i < 4; i++) {
      add(p.join(dir, 'native', 'build', picamLibraryName));
      final parent = p.dirname(dir);
      if (parent == dir) {
        break;
      }
      dir = parent;
    }
  }

  // 6. the working directory
  add(p.join(workingDirectory, picamLibraryName));
  add(p.join(workingDirectory, 'native', 'build', picamLibraryName));
  return candidates;
}

List<String> _commandLine() {
  try {
    final raw = File('/proc/self/cmdline').readAsBytesSync();
    return String.fromCharCodes(raw)
        .split('\u0000')
        .where((a) => a.isNotEmpty)
        .toList();
  } catch (_) {
    return const [];
  }
}

String? _packageLibDirectory() {
  try {
    // not available in AOT compiled programs, where it returns null
    final uri = Isolate.resolvePackageUriSync(
        Uri.parse('package:dart_picam/dart_picam.dart'));
    if (uri != null && uri.isScheme('file')) {
      return p.dirname(uri.toFilePath());
    }
  } catch (_) {}
  return null;
}

String? _scriptPath() {
  try {
    final script = Platform.script;
    if (script.isScheme('file')) {
      return script.toFilePath();
    }
  } catch (_) {}
  return null;
}

PicamBindings _load() {
  if (!Platform.isLinux) {
    throw PicamException(PicamErrorCode.unsupported,
        'dart_picam needs Linux with libcamera (Raspberry Pi OS); this is ${Platform.operatingSystem}');
  }
  final candidates = libraryCandidates(
    customPath: _customPath,
    environment: Platform.environment,
    resolvedExecutable: Platform.resolvedExecutable,
    commandLine: _commandLine(),
    workingDirectory: Directory.current.path,
    scriptPath: _scriptPath(),
    packageLibDirectory: _packageLibDirectory(),
  );

  DynamicLibrary? library;
  String? path;
  final failures = <String>[];
  for (final candidate in candidates) {
    // an explicit path is always tried; it may be a bare name for the
    // system loader
    if (_customPath == null && !File(candidate).existsSync()) {
      continue;
    }
    try {
      library = DynamicLibrary.open(candidate);
      path = candidate;
      break;
    } on ArgumentError catch (e) {
      // the file exists but does not load: most likely libcamera was updated
      failures.add('$candidate: ${e.message}');
    }
  }
  if (library == null && _customPath == null) {
    // LD_LIBRARY_PATH and the system library directories
    try {
      library = DynamicLibrary.open(picamLibraryName);
      path = picamLibraryName;
    } on ArgumentError catch (_) {}
  }
  if (library == null) {
    if (failures.isNotEmpty) {
      throw PicamException(
          PicamErrorCode.libraryNotFound,
          '$picamLibraryName could not be loaded:\n  ${failures.join('\n  ')}\n'
          'If libcamera was updated, rebuild the library with '
          '`dart run dart_picam:build_native`.');
    }
    throw PicamException(
        PicamErrorCode.libraryNotFound,
        '$picamLibraryName was not found. Build it on the Raspberry Pi with '
        '`dart run dart_picam:build_native`, or set its path with '
        'Picam.setCustomLibrary() or the $picamLibraryEnv environment variable.\n'
        'Searched:\n  ${candidates.join('\n  ')}\n  $picamLibraryName (system library path)');
  }

  // The version is checked before the other functions are looked up: an
  // older library lacks some of them, and that failure would hide the reason.
  final abi = libraryAbiVersion(library);
  if (abi != picamAbiVersion) {
    throw PicamException(
        PicamErrorCode.abiMismatch,
        '$path has ABI version $abi, this version of dart_picam needs '
        '$picamAbiVersion. Rebuild it with `dart run dart_picam:build_native`.');
  }
  final loaded = PicamBindings(library);
  _loadedPath = path;
  return loaded;
}

/// Throws a [PicamException] for a failed call without a camera handle.
Never throwGlobalError(int code) {
  final message = bindings.globalLastError().toDartString();
  throw PicamException(PicamErrorCode.fromValue(code),
      message.isEmpty ? 'native error $code' : message);
}
