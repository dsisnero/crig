require "../spec_helper"

# The whole-document parity harness (upstream `test_utils/raw_parity.rs`, #2680):
# a reply's `raw` read from the unary body of a turn and from the document a
# stream of the same turn rebuilds, compared after `comparable`.
module RawParity
  # Object keys every recording mints for itself, at any depth: reply, item and
  # call ids, and timestamps.
  MINTED_KEYS = %w[id created created_at completed_at]

  # `document` as parity compares it: `null`s, empty lists and empty objects,
  # which a unary body states and a stream may omit, are dropped, as are
  # `MINTED_KEYS` and the values at the JSON pointers in `minted`, which the two
  # recordings of a turn cannot share.
  def self.comparable(document : JSON::Any, minted : Array(String)) : JSON::Any
    copy = JSON.parse(document.to_json)
    minted.each { |pointer| remove(copy, pointer) }
    pruned(copy) || JSON::Any.new(nil)
  end

  # Remove the value at the JSON pointer `pointer`, when there is one.
  private def self.remove(document : JSON::Any, pointer : String) : Nil
    separator = pointer.rindex('/') || return
    parent = walk(document, pointer[1, separator]) || return
    key = pointer[(separator + 1)..].gsub("~1", "/").gsub("~0", "~")
    if fields = parent.as_h?
      fields.delete(key)
    elsif items = parent.as_a?
      index = key.to_i?
      items.delete_at(index) if index && !index.negative? && index < items.size
    end
  end

  # The value at `path`, which is JSON-pointer segments without their leading
  # slash, or nil when there is none.
  private def self.walk(document : JSON::Any, path : String) : JSON::Any?
    current = document
    path.split('/').reject(&.empty?).each do |segment|
      current = if fields = current.as_h?
                  fields[segment]? || return
                elsif items = current.as_a?
                  index = segment.to_i? || return
                  items[index]? || return
                else
                  return
                end
    end
    current
  end

  # `value` without empties and minted keys; nil when nothing is left.
  private def self.pruned(value : JSON::Any) : JSON::Any?
    case raw = value.raw
    when Nil
      nil
    when Hash
      fields = {} of String => JSON::Any
      raw.each do |key, entry|
        next if MINTED_KEYS.includes?(key)
        # A `null` (and an empty list or object) states nothing.
        next unless kept = pruned(entry)

        fields[key] = kept
      end
      fields.empty? ? nil : JSON::Any.new(fields)
    when Array
      items = raw.map { |entry| pruned(entry) || JSON::Any.new(nil) }
      items.empty? ? nil : JSON::Any.new(items)
    else
      value
    end
  end

  # The interaction `name` records: `file`, or `file#n` for its nth interaction
  # (from 1).
  def self.recorded_interaction(name : String) : Crig::Cassette::Interaction
    at = name.rindex('#')
    cassette = at ? name[0, at] : name
    interaction = at ? (name[(at + 1)..].to_i? || 1) : 1
    recording = Crig::Cassette.load(cassette)
    recorded = recording.interactions[interaction - 1]?
    raise "cassette #{name} records interaction #{interaction}" unless recorded

    recorded
  end

  # The recorded reply of `name`, as `recorded_interaction` reads it.
  def self.recorded_reply(name : String) : Crig::Cassette::Interaction::Response
    recorded_interaction(name).response
  end

  # Whether a recorded reply is a stream.
  def self.streamed?(reply : Crig::Cassette::Interaction::Response) : Bool
    !framing(reply).whole?
  end

  # `path` without its streaming suffix: the endpoint both shapes of a turn
  # share.
  def self.turn_endpoint(path : String) : String
    {"-stream", ":streamGenerateContent", ":generateContent"}.reduce(path) do |current, suffix|
      current.ends_with?(suffix) ? current[0, current.size - suffix.size] : current
    end
  end

  # `value` with every object's keys sorted, so two requests that differ only in
  # key order read the same.
  def self.canonical(value : JSON::Any) : String
    case raw = value.raw
    when Hash
      entries = raw.keys.sort!.map { |key| "#{key.to_json}:#{canonical(raw[key])}" }
      "{#{entries.join(",")}}"
    when Array
      "[#{raw.map { |item| canonical(item) }.join(",")}]"
    else
      value.to_json
    end
  end

  # `name` with its interaction number spelled out: `file` is `file#1`.
  def self.numbered(name : String) : String
    name.includes?('#') ? name : "#{name}#1"
  end

  # How a recorded body is framed: an event stream, newline-delimited JSON, or
  # one whole body.
  def self.framing(reply : Crig::Cassette::Interaction::Response) : Crig::HttpClient::Framing
    type = (reply.content_type || "").downcase
    return Crig::HttpClient::Framing::Sse if type.includes?("event-stream") || type.includes?("eventstream")
    return Crig::HttpClient::Framing::Ndjson if type.includes?("ndjson")

    Crig::HttpClient::Framing::Whole
  end

  # The request parity sends: the decoder and the document are what it
  # exercises, so it only has to be well formed.
  def self.request : Crig::Completion::Request::CompletionRequest
    Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("parity")],
    )
  end

  # The `raw` of the unary reply `unary` states and of a streamed reply folded
  # from `streamed`, on `wire`: each side served as the provider sent it.
  def self.raw_pair(
    wire,
    unary : String,
    streamed : Array(Crig::HttpClient::WireFrame),
  ) : {JSON::Any, JSON::Any}
    buffered = Crig::Driver::Model.new(
      wire,
      WireSpecLocalTransport.new(
        [Crig::HttpClient::WireFrame.text(unary)],
        document: JSON.parse(unary),
      ),
    ).call(request)

    stream = Crig::Driver::Model.new(wire, WireSpecStreamTransport.new(streamed)).stream(request)
    while stream.next_item
    end
    {buffered.raw_response, stream.finish.raw_response}
  end

  # `raw_pair` for a turn the corpus records both ways: `unary` and `streamed`
  # name an interaction under a provider's recordings (`file` or `file#n`).
  def self.raw_pair(wire, unary : String, streamed : String) : {JSON::Any, JSON::Any}
    reply = recorded_reply(streamed)
    raw_pair(wire, recorded_reply(unary).body, framing(reply).split(reply.body.to_slice))
  end

  # Check that a streamed reply's `raw` is the unary document of the same turn:
  # `raw_pair`, each side `comparable` with `minted`.
  def self.assert_parity(wire, unary : String, streamed : Array(Crig::HttpClient::WireFrame), minted : Array(String) = [] of String) : Nil
    assert_parity(wire, raw_pair(wire, unary, streamed), minted, unary)
  end

  # `assert_parity` for a recorded pair.
  def self.assert_parity(wire, unary : String, streamed : String, minted : Array(String) = [] of String) : Nil
    assert_parity(wire, raw_pair(wire, unary, streamed), minted, "#{unary} / #{streamed}")
  end

  private def self.assert_parity(wire, pair : {JSON::Any, JSON::Any}, minted : Array(String), name : String) : Nil
    expected = comparable(pair[0], minted)
    actual = comparable(pair[1], minted)
    # A unary reply that states no document proves nothing.
    raise "the unary reply of #{name} has no document" if expected.raw.nil?
    unless expected == actual
      raise "a streamed reply's raw is not the unary document of the same turn (#{name})\n" \
            "  unary:    #{expected.to_json}\n  streamed: #{actual.to_json}"
    end
  end
end
