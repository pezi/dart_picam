// Copyright (c) 2026, the dart_picam authors. All rights reserved. Use of this
// source code is governed by a BSD-style license that can be found in the
// LICENSE file.

// Hand written dart:ffi bindings of native/include/picam.h.
//
// Leaf vs. non-leaf: bindings are leaf (`isLeaf: true`) only when the native
// function returns immediately and never waits for the camera. Everything
// that can block (configure, start, stop, capture, recording, waiting for a
// frame) is a normal call, so the Dart VM can reach a safepoint meanwhile.

// This file is internal to the package, so the private typedefs never leak.
// ignore_for_file: library_private_types_in_public_api

import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// The ABI version these bindings were written for (PICAM_ABI_VERSION).
const int picamAbiVersion = 3;

/// PICAM_OK
const int picamOk = 0;

/// PICAM_ERR_AGAIN
const int picamErrAgain = -12;

/// PICAM_EVENT_FRAME
const int picamEventFrame = 1;

/// PICAM_EVENT_ERROR
const int picamEventError = 2;

/// Bits of picam_get_state().
const int picamStateConfigured = 1;
const int picamStateRunning = 2;
const int picamStateRecording = 4;
const int picamStateRecordingPaused = 8;
const int picamStateHasVideo = 16;

/// Opaque `picam_t`.
final class PicamHandle extends Opaque {}

/// `picam_config_t`
final class PicamConfig extends Struct {
  @Uint32()
  external int structSize;
  @Int32()
  external int useCase;
  @Uint32()
  external int mainWidth;
  @Uint32()
  external int mainHeight;
  @Uint32()
  external int previewWidth;
  @Uint32()
  external int previewHeight;
  @Uint32()
  external int sensorWidth;
  @Uint32()
  external int sensorHeight;
  @Uint32()
  external int sensorBitDepth;
  @Float()
  external double fps;
  @Int32()
  external int hflip;
  @Int32()
  external int vflip;
  @Uint32()
  external int bufferCount;
  @Uint32()
  external int outMainStride;
  @Uint32()
  external int outMainFrameSize;
  @Uint32()
  external int outColourSpace;
}

/// `picam_metadata_t`
final class PicamMetadata extends Struct {
  @Int64()
  external int sensorTimestampNs;
  @Int64()
  external int frameDurationUs;
  @Int32()
  external int exposureUs;
  @Float()
  external double analogueGain;
  @Float()
  external double digitalGain;
  @Float()
  external double lux;
  @Float()
  external double colourGainR;
  @Float()
  external double colourGainB;
  @Int32()
  external int colourTemperature;
  @Int32()
  external int aeState;
  @Uint32()
  external int sequence;
  @Uint32()
  external int reserved;
}

/// `picam_still_opts_t`
final class PicamStillOpts extends Struct {
  @Uint32()
  external int structSize;
  @Uint32()
  external int width;
  @Uint32()
  external int height;
  @Int32()
  external int quality;
  @Int32()
  external int settleTimeoutMs;
  @Int32()
  external int restore;
}

/// `picam_video_opts_t`
final class PicamVideoOpts extends Struct {
  @Uint32()
  external int structSize;
  @Int32()
  external int container;
  @Int32()
  external int bitrate;
  @Int32()
  external int intraPeriod;
  @Int32()
  external int profile;
  @Int32()
  external int inlineHeaders;
  @Int32()
  external int audio;
  @Int32()
  external int audioBitrate;
  @Int32()
  external int audioChannels;
  @Array(128)
  external Array<Uint8> audioDevice;
  @Int32()
  external int encoder;
}

/// Size of `picam_video_opts_t.audio_device`, including the final 0.
const int picamAudioDeviceLength = 128;

/// `picam_recording_stats_t`
final class PicamRecordingStats extends Struct {
  @Uint64()
  external int frames;
  @Uint64()
  external int bytes;
  @Uint64()
  external int dropped;
  @Int64()
  external int durationUs;
  @Int64()
  external int audioDurationUs;
  @Uint64()
  external int audioGaps;
  @Int32()
  external int encoder;
  @Int32()
  external int reserved;
}

/// `picam_frame_t`
final class PicamFrame extends Struct {
  external Pointer<Uint8> data;
  @Uint32()
  external int width;
  @Uint32()
  external int height;
  @Uint32()
  external int stride;
  @Uint32()
  external int size;
  @Uint64()
  external int sequence;
  @Int64()
  external int timestampNs;
  @Uint32()
  external int dropped;
  @Uint32()
  external int slot;
}

/// `void (*picam_event_cb)(int64_t user_data, int32_t event, int64_t arg)`
typedef PicamEventCallback = Void Function(
    Int64 userData, Int32 event, Int64 arg);

typedef _IntVoidN = Int32 Function();
typedef _IntVoidD = int Function();
typedef _StrVoidN = Pointer<Utf8> Function();
typedef _StrVoidD = Pointer<Utf8> Function();
typedef _VoidVoidN = Void Function();
typedef _VoidVoidD = void Function();
typedef _IntHandleN = Int32 Function(Pointer<PicamHandle>);
typedef _IntHandleD = int Function(Pointer<PicamHandle>);

typedef _SetLogLevelN = Void Function(Int32);
typedef _SetLogLevelD = void Function(int);
typedef _CameraInfoJsonN = Int32 Function(Int32, Int32, Pointer<Pointer<Utf8>>);
typedef _CameraInfoJsonD = int Function(int, int, Pointer<Pointer<Utf8>>);
typedef _JsonOutN = Int32 Function(Pointer<Pointer<Utf8>>);
typedef _JsonOutD = int Function(Pointer<Pointer<Utf8>>);
typedef _FreeN = Void Function(Pointer<Void>);
typedef _FreeD = void Function(Pointer<Void>);
typedef _OpenN = Int32 Function(Int32, Pointer<Pointer<PicamHandle>>);
typedef _OpenD = int Function(int, Pointer<Pointer<PicamHandle>>);
typedef _LastErrorN = Pointer<Utf8> Function(Pointer<PicamHandle>);
typedef _LastErrorD = Pointer<Utf8> Function(Pointer<PicamHandle>);
typedef _ConfigDefaultN = Void Function(Pointer<PicamConfig>, Int32);
typedef _ConfigDefaultD = void Function(Pointer<PicamConfig>, int);
typedef _ConfigureN = Int32 Function(
    Pointer<PicamHandle>, Pointer<PicamConfig>);
typedef _ConfigureD = int Function(Pointer<PicamHandle>, Pointer<PicamConfig>);
typedef _GetStateN = Int32 Function(Pointer<PicamHandle>, Pointer<Int32>);
typedef _GetStateD = int Function(Pointer<PicamHandle>, Pointer<Int32>);
typedef _SetControlN = Int32 Function(
    Pointer<PicamHandle>, Int32, Pointer<Double>, Int32);
typedef _SetControlD = int Function(
    Pointer<PicamHandle>, int, Pointer<Double>, int);
typedef _GetControlN = Int32 Function(
    Pointer<PicamHandle>, Int32, Pointer<Double>, Int32, Pointer<Int32>);
typedef _GetControlD = int Function(
    Pointer<PicamHandle>, int, Pointer<Double>, int, Pointer<Int32>);
typedef _GetMetadataN = Int32 Function(
    Pointer<PicamHandle>, Pointer<PicamMetadata>);
typedef _GetMetadataD = int Function(
    Pointer<PicamHandle>, Pointer<PicamMetadata>);
typedef _CaptureJpegFileN = Int32 Function(
    Pointer<PicamHandle>, Pointer<Utf8>, Pointer<PicamStillOpts>);
typedef _CaptureJpegFileD = int Function(
    Pointer<PicamHandle>, Pointer<Utf8>, Pointer<PicamStillOpts>);
typedef _CaptureJpegN = Int32 Function(Pointer<PicamHandle>,
    Pointer<PicamStillOpts>, Pointer<Pointer<Uint8>>, Pointer<Uint32>);
typedef _CaptureJpegD = int Function(Pointer<PicamHandle>,
    Pointer<PicamStillOpts>, Pointer<Pointer<Uint8>>, Pointer<Uint32>);
typedef _StartRecordingN = Int32 Function(
    Pointer<PicamHandle>, Pointer<Utf8>, Pointer<PicamVideoOpts>);
typedef _StartRecordingD = int Function(
    Pointer<PicamHandle>, Pointer<Utf8>, Pointer<PicamVideoOpts>);
typedef _StopRecordingN = Int32 Function(
    Pointer<PicamHandle>, Pointer<PicamRecordingStats>);
typedef _StopRecordingD = int Function(
    Pointer<PicamHandle>, Pointer<PicamRecordingStats>);
typedef _SetEventCallbackN = Int32 Function(
    Pointer<PicamHandle>, Pointer<NativeFunction<PicamEventCallback>>, Int64);
typedef _SetEventCallbackD = int Function(
    Pointer<PicamHandle>, Pointer<NativeFunction<PicamEventCallback>>, int);
typedef _FrameAcquireN = Int32 Function(
    Pointer<PicamHandle>, Pointer<PicamFrame>);
typedef _FrameAcquireD = int Function(
    Pointer<PicamHandle>, Pointer<PicamFrame>);
typedef _FrameWaitN = Int32 Function(
    Pointer<PicamHandle>, Int32, Pointer<PicamFrame>);
typedef _FrameWaitD = int Function(
    Pointer<PicamHandle>, int, Pointer<PicamFrame>);

/// `picam_abi_version()` of [library], without looking up anything else.
int libraryAbiVersion(DynamicLibrary library) => library
    .lookupFunction<_IntVoidN, _IntVoidD>('picam_abi_version', isLeaf: true)();

/// The functions of `libpicam.so`.
class PicamBindings {
  /// Looks up every function in [library].
  PicamBindings(DynamicLibrary library)
      : previewTexture = library.providesSymbol('picam_preview_texture')
            ? library.lookupFunction<
                Int32 Function(Pointer<PicamHandle>, Int32, Pointer<Int64>),
                int Function(Pointer<PicamHandle>, int,
                    Pointer<Int64>)>('picam_preview_texture')
            : null,
        abiVersion = library.lookupFunction<_IntVoidN, _IntVoidD>(
            'picam_abi_version',
            isLeaf: true),
        version = library.lookupFunction<_StrVoidN, _StrVoidD>('picam_version',
            isLeaf: true),
        libcameraVersion = library.lookupFunction<_StrVoidN, _StrVoidD>(
            'picam_libcamera_version',
            isLeaf: true),
        setLogLevel = library.lookupFunction<_SetLogLevelN, _SetLogLevelD>(
            'picam_set_log_level'),
        globalLastError = library.lookupFunction<_StrVoidN, _StrVoidD>(
            'picam_global_last_error',
            isLeaf: true),
        cameraCount =
            library.lookupFunction<_IntVoidN, _IntVoidD>('picam_camera_count'),
        cameraInfoJson =
            library.lookupFunction<_CameraInfoJsonN, _CameraInfoJsonD>(
                'picam_camera_info_json'),
        audioDevicesJson = library
            .lookupFunction<_JsonOutN, _JsonOutD>('picam_audio_devices_json'),
        free =
            library.lookupFunction<_FreeN, _FreeD>('picam_free', isLeaf: true),
        freePointer = library.lookup<NativeFunction<_FreeN>>('picam_free'),
        shutdown =
            library.lookupFunction<_VoidVoidN, _VoidVoidD>('picam_shutdown'),
        open = library.lookupFunction<_OpenN, _OpenD>('picam_open'),
        close = library.lookupFunction<_IntHandleN, _IntHandleD>('picam_close'),
        lastError = library.lookupFunction<_LastErrorN, _LastErrorD>(
            'picam_last_error',
            isLeaf: true),
        configDefault =
            library.lookupFunction<_ConfigDefaultN, _ConfigDefaultD>(
                'picam_config_default',
                isLeaf: true),
        configure =
            library.lookupFunction<_ConfigureN, _ConfigureD>('picam_configure'),
        start = library.lookupFunction<_IntHandleN, _IntHandleD>('picam_start'),
        stop = library.lookupFunction<_IntHandleN, _IntHandleD>('picam_stop'),
        getState =
            library.lookupFunction<_GetStateN, _GetStateD>('picam_get_state'),
        setControl = library.lookupFunction<_SetControlN, _SetControlD>(
            'picam_set_control',
            isLeaf: true),
        getControl = library.lookupFunction<_GetControlN, _GetControlD>(
            'picam_get_control',
            isLeaf: true),
        getMetadata = library.lookupFunction<_GetMetadataN, _GetMetadataD>(
            'picam_get_metadata',
            isLeaf: true),
        captureJpegFile =
            library.lookupFunction<_CaptureJpegFileN, _CaptureJpegFileD>(
                'picam_capture_jpeg_file'),
        captureJpeg = library
            .lookupFunction<_CaptureJpegN, _CaptureJpegD>('picam_capture_jpeg'),
        startRecording =
            library.lookupFunction<_StartRecordingN, _StartRecordingD>(
                'picam_start_recording'),
        pauseRecording = library
            .lookupFunction<_IntHandleN, _IntHandleD>('picam_pause_recording'),
        resumeRecording = library
            .lookupFunction<_IntHandleN, _IntHandleD>('picam_resume_recording'),
        stopRecording =
            library.lookupFunction<_StopRecordingN, _StopRecordingD>(
                'picam_stop_recording'),
        setEventCallback =
            library.lookupFunction<_SetEventCallbackN, _SetEventCallbackD>(
                'picam_set_event_callback'),
        frameAcquire = library.lookupFunction<_FrameAcquireN, _FrameAcquireD>(
            'picam_frame_acquire',
            isLeaf: true),
        frameWait = library
            .lookupFunction<_FrameWaitN, _FrameWaitD>('picam_frame_wait'),
        frameRelease = library.lookupFunction<_FrameAcquireN, _FrameAcquireD>(
            'picam_frame_release',
            isLeaf: true);

  final int Function(Pointer<PicamHandle>, int, Pointer<Int64>)? previewTexture;

  // int32_t picam_audio_devices_json(char **out_json);
  final _JsonOutD audioDevicesJson;

  // int32_t picam_abi_version(void);
  final _IntVoidD abiVersion;

  // const char *picam_version(void);
  final _StrVoidD version;

  // const char *picam_libcamera_version(void);
  final _StrVoidD libcameraVersion;

  // void picam_set_log_level(int32_t level);
  final _SetLogLevelD setLogLevel;

  // const char *picam_global_last_error(void);
  final _StrVoidD globalLastError;

  // int32_t picam_camera_count(void);
  final _IntVoidD cameraCount;

  // int32_t picam_camera_info_json(int32_t index, int32_t with_modes, char **out_json);
  final _CameraInfoJsonD cameraInfoJson;

  // void picam_free(void *p);
  final _FreeD free;

  /// `picam_free` as a native finalizer for typed data backed by native memory.
  final Pointer<NativeFunction<_FreeN>> freePointer;

  // void picam_shutdown(void);
  final _VoidVoidD shutdown;

  // int32_t picam_open(int32_t index, picam_t **out);
  final _OpenD open;

  // int32_t picam_close(picam_t *h);
  final _IntHandleD close;

  // const char *picam_last_error(picam_t *h);
  final _LastErrorD lastError;

  // void picam_config_default(picam_config_t *cfg, int32_t use_case);
  final _ConfigDefaultD configDefault;

  // int32_t picam_configure(picam_t *h, picam_config_t *cfg);
  final _ConfigureD configure;

  // int32_t picam_start(picam_t *h);
  final _IntHandleD start;

  // int32_t picam_stop(picam_t *h);
  final _IntHandleD stop;

  // int32_t picam_get_state(picam_t *h, int32_t *out);
  final _GetStateD getState;

  // int32_t picam_set_control(picam_t *h, int32_t id, const double *values, int32_t count);
  final _SetControlD setControl;

  // int32_t picam_get_control(picam_t *h, int32_t id, double *values, int32_t capacity,
  //                           int32_t *count);
  final _GetControlD getControl;

  // int32_t picam_get_metadata(picam_t *h, picam_metadata_t *out);
  final _GetMetadataD getMetadata;

  // int32_t picam_capture_jpeg_file(picam_t *h, const char *path,
  //                                 const picam_still_opts_t *opts);
  final _CaptureJpegFileD captureJpegFile;

  // int32_t picam_capture_jpeg(picam_t *h, const picam_still_opts_t *opts, uint8_t **data,
  //                            uint32_t *size);
  final _CaptureJpegD captureJpeg;

  // int32_t picam_start_recording(picam_t *h, const char *path,
  //                               const picam_video_opts_t *opts);
  final _StartRecordingD startRecording;

  final _IntHandleD pauseRecording;
  final _IntHandleD resumeRecording;

  // int32_t picam_stop_recording(picam_t *h, picam_recording_stats_t *out);
  final _StopRecordingD stopRecording;

  // int32_t picam_set_event_callback(picam_t *h, picam_event_cb cb, int64_t user_data);
  final _SetEventCallbackD setEventCallback;

  // int32_t picam_frame_acquire(picam_t *h, picam_frame_t *out);
  final _FrameAcquireD frameAcquire;

  // int32_t picam_frame_wait(picam_t *h, int32_t timeout_ms, picam_frame_t *out);
  final _FrameWaitD frameWait;

  // int32_t picam_frame_release(picam_t *h, const picam_frame_t *frame);
  final _FrameAcquireD frameRelease;
}
