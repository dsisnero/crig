require "./recording"
require "./replay_client"

module Crig
  module Cassette
    # The corpus the harness reads by default: the pinned `vendor/rig` checkout,
    # read in place. The provider cassettes are never copied into this
    # repository and never shipped with it.
    CASSETTES_DIR = File.expand_path(
      "../../../vendor/rig/crates/rig-cassette/fixtures/cassettes",
      __DIR__,
    )

    # Environment override, so a CI job or a scratch run can point the harness at
    # another corpus without touching the constant or the setter.
    CASSETTES_DIR_ENV = "CRIG_CASSETTE_ROOT"

    @@cassettes_dir : String? = nil

    # The directory cassette names resolve against: the setter when one was
    # used, else `CASSETTES_DIR_ENV`, else `CASSETTES_DIR`.
    def self.cassettes_dir : String
      @@cassettes_dir || ENV[CASSETTES_DIR_ENV]? || CASSETTES_DIR
    end

    # Point the harness at another corpus — a moved copy (`spec/cassettes`), a
    # recording of our own, or a working copy — without editing the harness.
    def self.cassettes_dir=(dir : String) : String
      @@cassettes_dir = File.expand_path(dir)
    end

    # Undo `cassettes_dir=`, back to `CASSETTES_DIR_ENV` or `CASSETTES_DIR`.
    def self.reset_cassettes_dir : String
      @@cassettes_dir = nil
      cassettes_dir
    end

    # The file a cassette name resolves to: an absolute path is taken as given
    # (the escape hatch for one-off cassettes), otherwise `cassettes_dir` joined
    # with the name — `openai/raw_capture_matrix/chat_raw_round_trips_typed`,
    # with or without the `.yaml`.
    def self.path_for(name : String) : String
      return name if Path[name].absolute?

      file = name.ends_with?(".yaml") ? name : "#{name}.yaml"
      File.join(cassettes_dir, file)
    end

    # The cell names of one matrix directory, sorted — the selection a matrix
    # spec makes so a cell names its case and a run never walks the corpus.
    def self.matrix(directory : String) : Array(String)
      dir = Path[directory].absolute? ? directory : File.join(cassettes_dir, directory)
      files = Dir.glob(File.join(dir, "*.yaml")).sort
      if files.empty?
        raise ParseError.new("no cassette matrix at #{dir}")
      end
      files.map { |path| File.basename(path, ".yaml") }
    end

    # Read one cassette.
    def self.load(name : String) : Recording
      Recording.load(path_for(name))
    end

    # Replay one cassette: the block gets the replaying client (for a
    # `Driver::Model`'s transport) and the recording (for `verify!`).
    def self.replay(name : String, &block : ReplayClient, Recording -> T) : T forall T
      recording = load(name)
      yield ReplayClient.new(recording), recording
    end
  end
end
