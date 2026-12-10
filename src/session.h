#pragma once

#include <atomic>
#include <cstdint>
#include <limits>
#include <memory>
#include <mutex>
#include <string>

namespace Steinberg { class IPlugView; }

namespace Sundara
{
class Session
{
public:
    struct Media
    {
        std::string path;
        double startSeconds = 0.0;
    };

    Media media() const
    {
        const std::lock_guard guard(mediaMutex);
        return currentMedia;
    }

    void setMedia(Media media)
    {
        const std::lock_guard guard(mediaMutex);
        currentMedia = std::move(media);
    }

    static constexpr auto unknown = std::numeric_limits<std::int64_t>::min();
    // Microseconds of DAW time and the playing flag in one atomic snapshot.
    std::atomic<std::int64_t> transport {unknown};

private:
    mutable std::mutex mediaMutex;
    Media currentMedia;
};

Steinberg::IPlugView* createPreview(std::shared_ptr<Session> session);
}
