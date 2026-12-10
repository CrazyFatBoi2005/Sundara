#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>

#include "base/source/fstreamer.h"
#include "pluginterfaces/gui/iplugview.h"
#include "pluginterfaces/vst/ivstaudioprocessor.h"
#include "pluginterfaces/vst/ivsteditcontroller.h"
#include "pluginterfaces/vst/ivstprocesscontext.h"
#include "public.sdk/source/common/memorystream.h"
#include "public.sdk/source/vst/hosting/hostclasses.h"
#include "public.sdk/source/vst/hosting/module.h"

#include <array>
#include <cmath>
#include <cstring>
#include <iostream>

using namespace Steinberg;
using namespace Steinberg::Vst;

namespace
{
AVPlayer* findPlayer(CALayer* layer)
{
    if ([layer isKindOfClass:[AVPlayerLayer class]])
        return ((AVPlayerLayer*)layer).player;
    for (CALayer* child in layer.sublayers)
        if (auto* player = findPlayer(child))
            return player;
    return nil;
}

AVPlayer* findPlayer(NSView* view)
{
    if (auto* player = findPlayer(view.layer))
        return player;
    for (NSView* child in view.subviews)
        if (auto* player = findPlayer(child))
            return player;
    return nil;
}

template <typename Condition>
bool waitFor(const Condition& condition)
{
    const auto limit = CACurrentMediaTime() + 4;
    while (CACurrentMediaTime() < limit)
    {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
        if (condition())
            return true;
    }
    return false;
}

bool matchesFrameColor(AVPlayerItemVideoOutput* video, CMTime time, std::array<int, 3> rgb)
{
    CMTime displayedTime = kCMTimeInvalid;
    CVPixelBufferRef pixels = [video copyPixelBufferForItemTime:time itemTimeForDisplay:&displayedTime];
    if (!pixels)
        return false;
    if (CVPixelBufferLockBaseAddress(pixels, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess)
    {
        CVPixelBufferRelease(pixels);
        return false;
    }
    const auto* bgra = static_cast<const uint8_t*>(CVPixelBufferGetBaseAddress(pixels));
    const bool matches = bgra && std::abs(bgra[2] - rgb[0]) <= 8
        && std::abs(bgra[1] - rgb[1]) <= 8 && std::abs(bgra[0] - rgb[2]) <= 8;
    CVPixelBufferUnlockBaseAddress(pixels, kCVPixelBufferLock_ReadOnly);
    CVPixelBufferRelease(pixels);
    const double expectedPTS = std::floor(CMTimeGetSeconds(time) * 30.0 + 1e-6) / 30.0;
    return matches && std::abs(CMTimeGetSeconds(displayedTime) - expectedPTS) < 0.001;
}

bool run(const char* pluginPath, const char* videoPath)
{
    [NSApplication sharedApplication];
    std::string error;
    auto module = VST3::Hosting::Module::create(pluginPath, error);
    if (!module)
    {
        std::cerr << error << '\n';
        return false;
    }
    const auto& factory = module->getFactory();
    const auto classes = factory.classInfos();
    if (classes.empty())
        return false;

    auto host = owned(new HostApplication);
    auto effect = factory.createInstance<IComponent>(classes.front().ID());
    if (!effect || effect->initialize(host) != kResultOk)
        return false;
    FUnknownPtr<IEditController> controller(effect);
    FUnknownPtr<IAudioProcessor> processor(effect);
    if (!controller || !processor)
        return false;

    MemoryStream saved;
    IBStreamer stream(&saved, kLittleEndian);
    const int size = static_cast<int>(std::strlen(videoPath));
    stream.writeInt32(1);
    stream.writeDouble(0.0);
    stream.writeInt32(size);
    stream.writeRaw(videoPath, size);
    saved.seek(0, IBStream::kIBSeekSet, nullptr);
    if (effect->setState(&saved) != kResultOk)
        return false;

    ProcessSetup setup {kRealtime, kSample32, 512, 48000.0};
    if (processor->setupProcessing(setup) != kResultOk || effect->setActive(true) != kResultOk
        || processor->setProcessing(true) != kResultOk)
        return false;

    NSView* parent = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 800, 620)];
    parent.wantsLayer = YES;
    auto view = owned(controller->createView(ViewType::kEditor));
    if (!view || view->attached((__bridge void*)parent, kPlatformTypeNSView) != kResultOk)
        return false;

    ProcessContext position {};
    position.sampleRate = setup.sampleRate;
    ProcessData data;
    data.processContext = &position;
    bool passed = true;
    auto* player = findPlayer(parent);
    auto* videoOutput = [[AVPlayerItemVideoOutput alloc] initWithPixelBufferAttributes:@{
        (NSString*)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA)
    }];
    [player.currentItem addOutput:videoOutput];
    struct Seek { double seconds; std::array<int, 3> rgb; };
    const std::array<Seek, 4> seeks {{{0.0, {24, 54, 70}}, {11.25, {81, 51, 27}},
                                     {4.75, {24, 54, 70}}, {17.95, {73, 38, 70}}}};
    for (const auto& seek : seeks)
    {
        const double seconds = seek.seconds;
        position.projectTimeSamples = static_cast<TSamples>(seconds * setup.sampleRate);
        processor->process(data);
        const bool arrived = player && waitFor([&] {
            return player.currentItem.status == AVPlayerItemStatusReadyToPlay
                && player.rate == 0.0
                && std::abs(CMTimeGetSeconds(player.currentTime) - seconds) < 0.001
                && matchesFrameColor(videoOutput, player.currentTime, seek.rgb);
        });
        std::cout << "Stopped seek to " << seconds << " s: "
                  << (arrived ? "PASS" : "FAIL")
                  << " (player " << (player ? "found" : "missing")
                  << ", status " << player.currentItem.status
                  << ", actual " << CMTimeGetSeconds(player.currentTime) << " s)\n";
        passed &= arrived;
    }

    view->removed();
    processor->setProcessing(false);
    effect->setActive(false);
    effect->terminate();
    return passed;
}
}

int main(int argc, char** argv)
{
    @autoreleasepool
    {
        if (argc != 3)
        {
            std::cerr << "Usage: SundaraTransportProbe Sundara.vst3 test-video.mp4\n";
            return 2;
        }
        return run(argv[1], argv[2]) ? 0 : 1;
    }
}
