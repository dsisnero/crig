require "yaml"
require "base64"
require "uri"
require "http/headers"

module Crig
  # The cassette replay harness (upstream `rig-cassette`'s HTTP half, #2397,
  # #2443). Test-only: it reads the provider recordings committed under
  # `vendor/rig/crates/rig-cassette/fixtures/cassettes` and replays them
  # through the production transport, so a spec exercises a decoder on the
  # bytes the provider actually sent. A recording the pinned release stopped
  # carrying (but a cell still needs) lives in `spec/cassettes/` and resolves
  # first — see `spec/cassettes/README.md` and `Crig::Cassette.path_for`.
  #
  # Only the HTTP replay half lives here. The crate's durable half — the effect
  # log, its recorder and its replayer — now ships in `src/crig/cassette/`
  # (feature 15B); the agent/ECS world replay and the `bedrock` event-stream
  # feature encode Rust runtimes, and record mode needs a proxy.
  module Cassette
    # Why a cassette could not be read.
    class ParseError < Exception
    end

    # A request no unconsumed interaction of the cassette matches. Upstream
    # answers such a request with a 404 and records the miss; a spec wants the
    # diagnostic instead (documented divergence).
    class UnmatchedRequest < Exception
    end

    # The interactions a session never read. Raised by
    # `Recording#verify!`, which a spec calls once it is done.
    class UnconsumedInteractions < Exception
    end
  end
end

require "./cassette/interaction"
require "./cassette/recording"
require "./cassette/replay_client"
require "./cassette/corpus"
