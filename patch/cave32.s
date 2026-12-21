# build.py assembles this as one unit. Include order fixes code and data layout.
# Keep shared labels, macros and section transitions in source order.

part_base:           .include "cave32/base.s"             # Game addresses, macros and shared row helpers
part_bindings:       .include "cave32/bindings.s"         # Page lifetime and per-row widget slots
part_pool:           .include "cave32/pool.s"             # Shared server identity and playlist presence
part_playlist:       .include "cave32/playlist.s"         # Playlist matching and applying filters
part_scheduler:      .include "cave32/scheduler.s"        # Rules queue, timed ping passes and refresh timing
part_requests:       .include "cave32/requests.s"         # Master request gates and page changes
part_rows:           .include "cave32/rows.s"             # Tag parsing, panel lookup and row filtering
part_visibility:     .include "cave32/visibility.s"       # Visible indices, selection and column ordering
part_responses:      .include "cave32/responses.s"        # Server arrivals, allocation and saved rows
part_callbacks:      .include "cave32/callbacks.s"        # Frame ticks and rules callbacks
part_completion:     .include "cave32/completion.s"       # Master completion and fallback
part_cache:          .include "cave32/cache.s"            # Cache paths, reading and writing
part_home_script:    .include "cave32/home_script.s"      # Home server list serialization
part_spawn:          .include "cave32/spawn.s"            # Browser panel creation from saved rows
part_favorites:      .include "cave32/favorites.s"        # Home list lifetime and Steam favorites
part_updater:        .include "cave32/updater.s"          # Update workers, OS calls and restart
part_home_requests:  .include "cave32/home_requests.s"    # URL commands and Home list queries
part_services:       .include "cave32/services.s"         # Menu service startup and retries
part_profile:        .include "cave32/profile.s"          # Menu paint, profile, version and mode settings
part_mute:           .include "cave32/mute.s"             # Chat, voice and sound hooks
part_options:        .include "cave32/options.s"          # Options commands and spam settings
part_caption:        .include "caption.s"

part_end:            .include "cave32/data.s"             # Shared state, buffers and strings
