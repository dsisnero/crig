# A journal recorder: what a host writes when it wants the effect log the port does
# not ship (upstream `serve::Recorder`, #2538, implemented in `rig-cassette`'s
# effect log and `rig-agent`'s bus).
#
# It records one `EffectRecord` per dispatch — the port's wire form — so the
# interface is proven to produce what a replayer reads: the key, the effect a
# layer's patch replaced, the handler's answer, a streamed dispatch's items when
# they were wanted, the parent and scope it came from, and the output a tool
# published before resolving. It lives here, not in `src/`, because the packaging
# decision (`plans/v43.md`, **Packaging decisions**) says the library ships the
# interface and no implementation: upstream's two producers are runtimes this port
# does not have.
class Crig::Serve::Journal < Crig::Serve::Recorder
  # One dispatch, open until it resolves.
  private class Open
    property kind : Crig::Effect::EffectKind
    getter key : Crig::Effect::HandlerKey
    getter origin : Crig::Serve::Origin
    getter transcript = Crig::Streaming::Transcript.new
    property tool_output : Crig::Tool::ToolResultContext?

    def initialize(@key, @kind, @origin)
      @tool_output = nil
    end
  end

  # The records this journal closed, in the order they resolved.
  getter records = [] of Crig::Effect::EffectRecord
  # Every description it was handed, in the order it heard them.
  getter handlers_seen = [] of Crig::Effect::HandlerDescriptor
  # Whether streamed items are wanted verbatim.
  property? keep_events = false
  # Who each kept streamed reply was from, by dispatch.
  getter origins = {} of Crig::Effect::EffectId => Crig::Completion::Origin

  @open : Hash(Crig::Effect::EffectId, Open)

  def initialize
    @open = {} of Crig::Effect::EffectId => Open
  end

  def handlers(handlers : Array(Crig::Effect::HandlerDescriptor)) : Nil
    @handlers_seen.concat(handlers)
  end

  def begin(
    id : Crig::Effect::EffectId,
    key : Crig::Effect::HandlerKey,
    kind : Crig::Effect::EffectKind,
    origin : Crig::Serve::Origin,
  ) : Nil
    @open[id] = Open.new(key, kind, origin)
  end

  def discard(id : Crig::Effect::EffectId) : Nil
    @open.delete(id)
  end

  def patch(id : Crig::Effect::EffectId, kind : Crig::Effect::EffectKind) : Nil
    @open[id]?.try(&.kind = kind)
  end

  def keep_events? : Bool
    @keep_events
  end

  def origin(id : Crig::Effect::EffectId, origin : Crig::Completion::Origin) : Nil
    @origins[id] = origin
  end

  def event(
    id : Crig::Effect::EffectId,
    item : Crig::Streaming::Item(Crig::Streaming::StreamEvent),
  ) : Nil
    return unless @keep_events

    @open[id]?.try(&.transcript.push(item))
  end

  def tool_output(id : Crig::Effect::EffectId, output : Crig::Tool::ToolResultContext) : Nil
    @open[id]?.try(&.tool_output = output)
  end

  def resolve(
    id : Crig::Effect::EffectId,
    outcome : Crig::Effect::Outcome | Crig::ErrorReport,
  ) : Nil
    opened = @open.delete(id)
    return unless opened

    @records << Crig::Effect::EffectRecord.new(
      tool_output: opened.tool_output,
      id: id,
      key: opened.key,
      kind: opened.kind,
      outcome: outcome,
      events: opened.transcript.items.empty? ? nil : opened.transcript,
      parent: opened.origin.parent,
      scope: opened.origin.scope,
    )
  end
end
