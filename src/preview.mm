#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#include "session.h"
#include "public.sdk/source/common/pluginview.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace
{
constexpr CGFloat width = 752, height = 580;
NSColor* color(unsigned hex)
{
    return [NSColor colorWithSRGBRed:((hex >> 16) & 255) / 255.0
                              green:((hex >> 8) & 255) / 255.0
                               blue:(hex & 255) / 255.0 alpha:1];
}

NSTextField* label(NSString* title, CGFloat size, NSFontWeight weight, unsigned tint)
{
    auto* field = [NSTextField labelWithString:title];
    field.font = [NSFont systemFontOfSize:size weight:weight];
    field.textColor = color(tint);
    field.lineBreakMode = NSLineBreakByTruncatingMiddle;
    return field;
}

NSView* panel(unsigned background, unsigned border, CGFloat corner)
{
    NSView* view = [NSView new];
    view.wantsLayer = YES;
    view.layer.backgroundColor = color(background).CGColor;
    view.layer.cornerRadius = corner;
    view.layer.borderColor = color(border).CGColor;
    view.layer.borderWidth = 1;
    view.layer.masksToBounds = YES;
    return view;
}

NSString* timecode(double seconds)
{
    if (!std::isfinite(seconds))
        return @"--:--:--.---";
    const long long ms = std::llround(std::abs(seconds) * 1000);
    return [NSString stringWithFormat:@"%@%02lld:%02lld:%02lld.%03lld",
            seconds < 0.0 ? @"−" : @"", ms / 3600000, ms / 60000 % 60,
            ms / 1000 % 60, ms % 1000];
}
}

@interface SundaraPreviewView : NSView <NSDraggingDestination>
- (instancetype)initWithSession:(std::shared_ptr<Sundara::Session>)session;
- (void)stop;
@end

@implementation SundaraPreviewView
{
    std::shared_ptr<Sundara::Session> session;
    AVPlayer* player;
    AVPlayerLayer* video;
    NSView* monitor;
    NSView* progressTrack;
    NSView* progressFill;
    NSTextField* title;
    NSTextField* state;
    NSTextField* clock;
    NSTextField* offset;
    NSTextField* placeholder;
    NSTextField* instruction;
    NSButton* setStart;
    NSButton* resetStart;
    NSTimer* timer;
    std::int64_t lastTransport;
    double positionHostTime;
    double alignedStart;
    double requestedTime;
    CFTimeInterval lastTransportChange;
    bool wasFollowing;
    bool pendingSeek;
    NSUInteger seekGeneration;
}

- (BOOL)isFlipped { return YES; }

- (instancetype)initWithSession:(std::shared_ptr<Sundara::Session>)model
{
    self = [super initWithFrame:NSMakeRect(0, 0, width, height)];
    if (!self)
        return nil;

    session = std::move(model);
    self.wantsLayer = YES;
    self.layer.backgroundColor = color(0x11171C).CGColor;
    self.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    [self registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    lastTransport = Sundara::Session::unknown;
    positionHostTime = NAN;
    requestedTime = NAN;

    NSTextField* wordmark = label(@"Sundara", 26, NSFontWeightSemibold, 0xEDF2F2);
    wordmark.frame = NSMakeRect(24, 18, 175, 34);
    wordmark.accessibilityLabel = @"Sundara video preview";
    [self addSubview:wordmark];

    title = label(@"Video preview", 12, NSFontWeightMedium, 0x9DAEB7);
    title.frame = NSMakeRect(25, 52, 520, 20);
    [self addSubview:title];

    NSButton* open = [NSButton buttonWithTitle:@"Open Video…" target:self action:@selector(openVideo:)];
    open.bezelStyle = NSBezelStyleRounded;
    open.contentTintColor = color(0x89EACF);
    open.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    open.frame = NSMakeRect(592, 25, 138, 33);
    [self addSubview:open];

    monitor = panel(0x080C10, 0x2B3941, 13);
    monitor.frame = NSMakeRect(24, 81, 704, 396);
    [self addSubview:monitor];

    player = [AVPlayer new];
    player.muted = YES;
    player.actionAtItemEnd = AVPlayerActionAtItemEndPause;
    player.automaticallyWaitsToMinimizeStalling = NO;
    video = [AVPlayerLayer playerLayerWithPlayer:player];
    video.videoGravity = AVLayerVideoGravityResizeAspect;
    video.frame = monitor.bounds;
    [monitor.layer addSublayer:video];

    placeholder = label(@"Open a reference video", 22, NSFontWeightSemibold, 0xEDF2F2);
    placeholder.alignment = NSTextAlignmentCenter;
    placeholder.frame = NSMakeRect(72, 156, 560, 32);
    [monitor addSubview:placeholder];
    instruction = label(@"Drop a video here or choose Open Video", 13, NSFontWeightRegular, 0x9DAEB7);
    instruction.alignment = NSTextAlignmentCenter;
    instruction.frame = NSMakeRect(72, 193, 560, 21);
    [monitor addSubview:instruction];

    progressTrack = panel(0x26353B, 0x26353B, 2);
    progressTrack.frame = NSMakeRect(24, 488, 704, 4);
    progressFill = panel(0x81E6C7, 0x81E6C7, 2);
    [progressTrack addSubview:progressFill];
    [self addSubview:progressTrack];

    clock = label(@"--:--:--.---", 23, NSFontWeightMedium, 0xEDF2F2);
    clock.font = [NSFont monospacedDigitSystemFontOfSize:23 weight:NSFontWeightMedium];
    clock.frame = NSMakeRect(24, 504, 197, 28);
    clock.accessibilityLabel = @"Video position";
    [self addSubview:clock];

    state = label(@"No video loaded", 12, NSFontWeightMedium, 0xA4B4BC);
    state.frame = NSMakeRect(25, 536, 285, 21);
    [self addSubview:state];

    offset = label(@"Start at project zero", 12, NSFontWeightMedium, 0xA4B4BC);
    offset.alignment = NSTextAlignmentRight;
    offset.frame = NSMakeRect(434, 536, 292, 21);
    [self addSubview:offset];

    setStart = [NSButton buttonWithTitle:@"Set Start Here" target:self action:@selector(setVideoStart:)];
    setStart.frame = NSMakeRect(518, 501, 124, 31);
    setStart.toolTip = @"Align the first video frame to the current FL Studio playhead";
    [self addSubview:setStart];

    resetStart = [NSButton buttonWithTitle:@"Reset" target:self action:@selector(resetVideoStart:)];
    resetStart.frame = NSMakeRect(651, 501, 78, 31);
    resetStart.toolTip = @"Align the start of the video to the start of the project";
    [self addSubview:resetStart];

    const auto saved = session->media();
    alignedStart = saved.startSeconds;
    if (!saved.path.empty())
    {
        NSString* path = [NSString stringWithUTF8String:saved.path.c_str()];
        if (path.length)
            [self loadVideo:[NSURL fileURLWithPath:path] persist:NO];
    }

    __weak SundaraPreviewView* target = self;
    timer = [NSTimer timerWithTimeInterval:1.0 / 60.0 repeats:YES block:^(NSTimer*) {
        [target updatePreview];
    }];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    [self updatePreview];
    return self;
}

- (void)stop
{
    [timer invalidate];
    timer = nil;
    ++seekGeneration;
    [player.currentItem cancelPendingSeeks];
    [player pause];
    video.player = nil;
}

- (void)openVideo:(id)sender
{
    NSOpenPanel* picker = [NSOpenPanel openPanel];
    picker.title = @"Open Reference Video";
    picker.prompt = @"Open Video";
    picker.allowedContentTypes = @[UTTypeMovie, UTTypeMPEG4Movie, UTTypeQuickTimeMovie];
    __weak SundaraPreviewView* target = self;
    [picker beginWithCompletionHandler:^(NSModalResponse result) {
        if (result == NSModalResponseOK)
            [target loadVideo:picker.URL persist:YES];
    }];
}

- (void)loadVideo:(NSURL*)url persist:(BOOL)persist
{
    if (!url.isFileURL || !url.path.length)
        return;
    ++seekGeneration;
    [player.currentItem cancelPendingSeeks];
    [player pause];
    pendingSeek = false;
    wasFollowing = false;
    requestedTime = NAN;
    AVURLAsset* asset = [AVURLAsset URLAssetWithURL:url options:@{
        AVURLAssetPreferPreciseDurationAndTimingKey: @YES
    }];
    [player replaceCurrentItemWithPlayerItem:[AVPlayerItem playerItemWithAsset:asset]];
    title.stringValue = url.lastPathComponent;
    placeholder.stringValue = @"Opening video…";
    instruction.stringValue = @"";
    placeholder.hidden = instruction.hidden = NO;
    state.stringValue = @"Opening video…";
    const char* path = url.path.fileSystemRepresentation;
    if (persist && path)
        session->setMedia({path, alignedStart});
}

- (void)setVideoStart:(id)sender
{
    if (std::isfinite(positionHostTime))
        [self changeVideoStart:positionHostTime];
}

- (void)resetVideoStart:(id)sender { [self changeVideoStart:0.0]; }

- (void)changeVideoStart:(double)seconds
{
    alignedStart = seconds;
    auto media = session->media();
    media.startSeconds = seconds;
    session->setMedia(std::move(media));
    [self updatePreview];
}

- (NSURL*)draggedURL:(id<NSDraggingInfo>)info
{
    return [[info.draggingPasteboard readObjectsForClasses:@[[NSURL class]]
            options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}] firstObject];
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
    NSURL* url = [self draggedURL:info];
    UTType* type = url.pathExtension.length ? [UTType typeWithFilenameExtension:url.pathExtension] : nil;
    return [type conformsToType:UTTypeMovie] ? NSDragOperationCopy : NSDragOperationNone;
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
    NSURL* url = [self draggedURL:info];
    if (!url || [self draggingEntered:info] == NSDragOperationNone)
        return NO;
    [self loadVideo:url persist:YES];
    return YES;
}

- (void)updatePreview
{
    const auto snapshot = session->transport.load(std::memory_order_relaxed);
    const auto now = CACurrentMediaTime();
    if (snapshot != lastTransport)
    {
        lastTransport = snapshot;
        lastTransportChange = now;
    }
    const bool known = snapshot != Sundara::Session::unknown;
    const bool playing = known && (snapshot & 1) && now - lastTransportChange < 0.25;
    positionHostTime = known ? (snapshot - (snapshot & 1)) / 2000000.0 : NAN;
    const double videoTime = known ? positionHostTime - alignedStart : 0.0;
    AVPlayerItem* item = player.currentItem;
    const double duration = item ? CMTimeGetSeconds(item.duration) : NAN;
    const bool ready = item.status == AVPlayerItemStatusReadyToPlay
        && std::isfinite(duration) && duration > 0.0;
    setStart.enabled = ready && known;
    resetStart.enabled = ready && alignedStart != 0.0;
    NSString* startText = alignedStart == 0.0 ? @"Start at project zero"
        : [@"Start  " stringByAppendingString:timecode(alignedStart)];
    if (![offset.stringValue isEqualToString:startText])
        offset.stringValue = startText;

    if (!item)
        return;
    if (item.status == AVPlayerItemStatusFailed)
    {
        placeholder.stringValue = @"Unable to open video";
        instruction.stringValue = @"Choose an accessible MP4 or MOV file";
        state.stringValue = @"Media unavailable";
        return;
    }
    if (!ready)
        return;

    placeholder.hidden = instruction.hidden = YES;
    const bool within = videoTime >= 0.0 && videoTime < duration;
    const bool follow = playing && within;
    const double targetTime = std::clamp(videoTime, 0.0, std::max(0.0, duration - 0.001));
    NSString* currentTime = timecode(targetTime);
    if (![clock.stringValue isEqualToString:currentTime])
        clock.stringValue = currentTime;
    NSString* status = !known ? @"Waiting for host" : !within ? @"Outside video range"
        : follow ? @"Playing · Host sync" : @"Paused · Host sync";
    if (![state.stringValue isEqualToString:status])
    {
        state.stringValue = status;
        state.textColor = color(known && within ? 0x81E6C7 : 0xA4B4BC);
    }
    progressFill.frame = NSMakeRect(0, 0, 704 * (targetTime / duration), 4);

    const double playerTime = CMTimeGetSeconds(player.currentTime);
    const bool jumped = follow && std::isfinite(playerTime)
        && std::abs(playerTime - targetTime) > 0.080;
    const bool changed = !std::isfinite(requestedTime) || std::abs(requestedTime - targetTime) > 0.00025;
    const bool needsSeek = wasFollowing != follow || (follow ? jumped : changed);
    wasFollowing = follow;

    if (!follow && player.rate != 0)
        [player pause];
    if (!needsSeek)
        return;

    // On a stopped drag the newest cursor position supersedes an in-flight seek.
    if (pendingSeek && (follow || !changed))
        return;
    if (pendingSeek)
        [item cancelPendingSeeks];

    requestedTime = targetTime;
    pendingSeek = true;
    const auto generation = ++seekGeneration;
    const CMTime tolerance = follow ? CMTimeMake(8, 1000) : kCMTimeZero;
    __weak SundaraPreviewView* target = self;
    [player seekToTime:CMTimeMakeWithSeconds(targetTime, 1000000)
       toleranceBefore:tolerance toleranceAfter:tolerance completionHandler:^(BOOL finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SundaraPreviewView* preview = target;
            if (!preview || preview->seekGeneration != generation)
                return;
            preview->pendingSeek = false;
            if (finished && preview->wasFollowing)
                [preview->player playImmediatelyAtRate:1.0];
            if (!finished)
                preview->requestedTime = NAN;
        });
    }];
}
@end

namespace Sundara
{
class Preview final : public Steinberg::CPluginView
{
public:
    explicit Preview(std::shared_ptr<Session> session)
        : session(std::move(session))
    {
        setRect({0, 0, static_cast<Steinberg::int32>(width), static_cast<Steinberg::int32>(height)});
    }

    Steinberg::tresult PLUGIN_API isPlatformTypeSupported(Steinberg::FIDString type) override
    {
        return type && std::strcmp(type, Steinberg::kPlatformTypeNSView) == 0
            ? Steinberg::kResultTrue : Steinberg::kResultFalse;
    }

    Steinberg::tresult PLUGIN_API attached(void* parent, Steinberg::FIDString type) override
    {
        if (!parent || isAttached() || isPlatformTypeSupported(type) != Steinberg::kResultTrue)
            return Steinberg::kResultFalse;
        view = [[SundaraPreviewView alloc] initWithSession:session];
        [(__bridge NSView*)parent addSubview:view];
        return CPluginView::attached(parent, type);
    }

    Steinberg::tresult PLUGIN_API removed() override
    {
        [view stop];
        [view removeFromSuperview];
        view = nil;
        return CPluginView::removed();
    }

private:
    std::shared_ptr<Session> session;
    SundaraPreviewView* view = nil;
};

Steinberg::IPlugView* createPreview(std::shared_ptr<Session> session)
{
    return new Preview(std::move(session));
}
}
