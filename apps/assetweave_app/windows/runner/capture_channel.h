#ifndef RUNNER_CAPTURE_CHANNEL_H_
#define RUNNER_CAPTURE_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

#include <memory>

class CaptureChannel;

struct DeleteCaptureChannel {
  void operator()(CaptureChannel* channel) const;
};

// The custom deleter revokes the OLE target before destroying the view.
using OwnedCaptureChannel = std::unique_ptr<CaptureChannel, DeleteCaptureChannel>;

OwnedCaptureChannel AttachCaptureChannel(HWND owner, HWND view,
                                        flutter::BinaryMessenger* messenger);

#endif  // RUNNER_CAPTURE_CHANNEL_H_
