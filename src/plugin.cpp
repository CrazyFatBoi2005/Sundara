#include "session.h"

#include "base/source/fstreamer.h"
#include "pluginterfaces/vst/ivstprocesscontext.h"
#include "public.sdk/source/main/pluginfactory.h"
#include "public.sdk/source/vst/vstsinglecomponenteffect.h"

#include <algorithm>
#include <cmath>
#include <cstring>

using namespace Steinberg;
using namespace Steinberg::Vst;

namespace Sundara
{
class Plugin final : public SingleComponentEffect
{
public:
    static FUnknown* createInstance(void*) { return static_cast<IComponent*>(new Plugin); }

    tresult PLUGIN_API initialize(FUnknown* host) override
    {
        const auto result = SingleComponentEffect::initialize(host);
        if (result != kResultOk)
            return result;
        addAudioInput(STR16("Input"), SpeakerArr::kStereo);
        addAudioOutput(STR16("Output"), SpeakerArr::kStereo);
        return kResultOk;
    }

    uint32 PLUGIN_API getProcessContextRequirements() override
    {
        return IProcessContextRequirements::kNeedTransportState;
    }

    tresult PLUGIN_API setBusArrangements(SpeakerArrangement* in, int32 inputs,
                                         SpeakerArrangement* out, int32 outputs) override
    {
        if (inputs != 1 || outputs != 1 || in[0] != out[0]
            || (in[0] != SpeakerArr::kStereo && in[0] != SpeakerArr::kMono))
            return kResultFalse;
        return SingleComponentEffect::setBusArrangements(in, inputs, out, outputs);
    }

    tresult PLUGIN_API canProcessSampleSize(int32 format) override
    {
        return format == kSample32 || format == kSample64 ? kResultTrue : kResultFalse;
    }

    tresult PLUGIN_API setProcessing(TBool) override { return kResultOk; }

    tresult PLUGIN_API process(ProcessData& data) override
    {
        if (const auto* context = data.processContext;
            context && context->sampleRate > 0.0 && data.processMode != kOffline)
        {
            const auto micros = static_cast<std::int64_t>(std::llround(
                static_cast<double>(context->projectTimeSamples) / context->sampleRate * 1000000.0));
            const auto playing = (context->state & ProcessContext::kPlaying) != 0;
            session->transport.store(micros * 2 + playing, std::memory_order_relaxed);
        }

        if (data.numSamples <= 0 || data.numOutputs == 0)
            return kResultOk;

        auto& output = data.outputs[0];
        const auto* input = data.numInputs ? &data.inputs[0] : nullptr;
        const auto channels = input ? std::min(input->numChannels, output.numChannels) : 0;
        output.silenceFlags = 0;
        const bool wide = data.symbolicSampleSize == kSample64;
        const auto bytes = static_cast<std::size_t>(data.numSamples) *
            (wide ? sizeof(Sample64) : sizeof(Sample32));

        for (int channel = 0; channel < output.numChannels; ++channel)
        {
            const uint64 mask = uint64 {1} << channel;
            void* destination = wide ? static_cast<void*>(output.channelBuffers64[channel])
                                     : static_cast<void*>(output.channelBuffers32[channel]);
            if (!destination)
                continue;
            if (channel >= channels || (input->silenceFlags & mask))
            {
                std::memset(destination, 0, bytes);
                output.silenceFlags |= mask;
                continue;
            }
            const void* source = wide ? static_cast<const void*>(input->channelBuffers64[channel])
                                      : static_cast<const void*>(input->channelBuffers32[channel]);
            if (!source)
            {
                std::memset(destination, 0, bytes);
                output.silenceFlags |= mask;
            }
            else if (source != destination)
            {
                std::memcpy(destination, source, bytes);
            }
        }
        return kResultOk;
    }

    IPlugView* PLUGIN_API createView(FIDString name) override
    {
        if (name && std::strcmp(name, ViewType::kEditor) == 0)
            return createPreview(session);
        return nullptr;
    }

    tresult PLUGIN_API getState(IBStream* state) override
    {
        if (!state)
            return kInvalidArgument;
        IBStreamer writer(state, kLittleEndian);
        const auto media = session->media();
        const auto length = static_cast<int32>(media.path.size());
        return writer.writeInt32(1) && writer.writeDouble(media.startSeconds)
            && writer.writeInt32(length)
            && (length == 0 || writer.writeRaw(media.path.data(), length) == length)
            ? kResultOk : kResultFalse;
    }

    tresult PLUGIN_API setState(IBStream* state) override
    {
        if (!state)
            return kInvalidArgument;
        IBStreamer reader(state, kLittleEndian);
        Session::Media media;
        int32 version = 0, length = 0;
        if (!reader.readInt32(version) || version != 1
            || !reader.readDouble(media.startSeconds) || !std::isfinite(media.startSeconds)
            || !reader.readInt32(length) || length < 0 || length > 32768)
            return kResultFalse;
        media.path.resize(static_cast<std::size_t>(length));
        if (length && reader.readRaw(media.path.data(), length) != length)
            return kResultFalse;
        session->setMedia(std::move(media));
        return kResultOk;
    }

private:
    std::shared_ptr<Session> session = std::make_shared<Session>();
};
}

BEGIN_FACTORY_DEF("Sundara", "https://github.com/CrazyFatBoi2005/Sundara", "")
    DEF_CLASS2(INLINE_UID(0x167FF6B3, 0x32F749C8, 0xAE218CCE, 0xB5BD4682),
        PClassInfo::kManyInstances, kVstAudioEffectClass, "Sundara",
        0, "Fx|Tools", "0.1.0", kVstVersionString, Sundara::Plugin::createInstance)
END_FACTORY
