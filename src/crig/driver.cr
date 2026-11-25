require "json"
require "./wire"
require "./wire/reply"
require "./wire/shared"
require "./wire/out"
require "./wire/decoder"
require "./wire/json_decoder"
require "./wire/exchange"
require "./wire/opened"
require "./wire/transport"
require "./streaming/event"

module Crig
  # The frame-fed driver core (upstream `driver`, #2538, #2613): classify a
  # reply's frames, decode known events into the reply's writer, absorb them
  # into the fold, and finish the response. `Model`/`Streamed` read a live
  # reply, and `HttpTransport` sends a wire's request over any
  # `HttpClientExt`; the observing transport arrives with the observation
  # adapter (Phase 6).
  module Driver
    # What the driver does with a classified frame (upstream
    # `driver::triage`): a known event becomes an event item, an unmodeled
    # payload becomes an unknown item (always delivered, never folded into the
    # answer), and a corrupt frame is the error that ends the reply.
    def self.triage(event : Wire::WireEvent(E)) : Streaming::Item(E) forall E
      case event.kind
      when .known?
        Streaming::Item(E).event(event.known.as(E))
      when .unknown?
        Streaming::Item(E).unknown(event.payload.as(Streaming::UnknownPayload))
      else
        # A corrupt frame ends the reply as the unified decode failure
        # (upstream `ProviderError::from(serde_json::Error)`): the caller reads
        # the same kind it reads off any other failed operation.
        raise Crig::ProviderError.json(
          event.error || JSON::ParseException.new("malformed frame", 0, 0),
        )
      end
    end

    # Decode one frame already in hand into `shared`, as the streaming reader
    # does (upstream `driver::step`). `DE` is the decoder's own event type,
    # distinct from the operation's `E`.
    def self.step(
      decoder : Wire::Decoder(Op, DE, Frame, OutT),
      shared : Wire::Shared(Op, E, EndT, F),
      frame : Frame,
    ) : Wire::Flow forall Op, DE, Frame, OutT, E, EndT, F
      item = triage(decoder.classify(frame))
      if item.kind.event?
        decoder.decode(item.event.as(DE), Wire::Out(Op, E, EndT, F).new(shared))
      else
        Wire::Out(Op, E, EndT, F).new(shared).unknown(item.unknown.as(Streaming::UnknownPayload))
        Wire::Flow::More
      end
    end

    # Feed frames already in hand through `decoder` into `shared` as the
    # streaming reader does (upstream `driver::feed`): the reply ends at the
    # provider's end, or the decoder decides at EOF.
    #
    # `reassemble`, when the wire names one, sees every frame **before** the
    # decoder reads it — including one the decoder classifies as unknown or
    # corrupt — because the document a reply's frames add up to is the wire's
    # reassembler's to build, not the decoder's.
    def self.feed(
      decoder : Wire::Decoder(Op, DE, Frame, OutT),
      shared : Wire::Shared(Op, E, EndT, F),
      frames : Enumerable(Frame),
      reassemble = nil,
    ) : Nil forall Op, DE, Frame, OutT, E, EndT, F
      frames.each do |frame|
        reassemble.try(&.absorb(frame))
        return if step(decoder, shared, frame).ended?
      end
      writer = Wire::Out(Op, E, EndT, F).new(shared)
      raise Crig::ProviderError.truncated if decoder.eof(writer).more?
    end

    # Fold a fed reply (upstream `driver::settle`): absorb its event items
    # into the fold, then finish it with the provider's end and the driver's
    # facts. The reply's `raw` stands unless it is null, when the decoder's
    # record does — an interim the family reassemblers in `plans/v44.md` Phase 5
    # retire, one wire at a time.
    def self.settle(
      shared : Wire::Shared(Op, E, EndT, F),
      reply : Wire::Reply,
    ) : Op::Response forall Op, E, EndT, F
      shared.items.each do |item|
        shared.fold.absorb(item.event.as(E)) if item.kind.event?
      end
      raw = reply.raw.raw.nil? ? (shared.raw || JSON::Any.new(nil)) : reply.raw
      final = Wire::Reply.new(
        provider: reply.provider,
        raw: raw,
        provider_request_id: reply.provider_request_id,
        api: reply.api,
      )
      end_value = shared.end_value || raise Crig::ProviderError.truncated
      shared.fold.finish(end_value, final)
    end

    # Decode a reply whose frames are already in hand through `wire`'s decoder
    # and `fold`, without a transport (upstream `driver::decode_frames`).
    def self.decode_frames(wire : WR, fold : F, frames, reply : Wire::Reply) forall WR, F
      shared = Wire::Shared(WR::Op, WR::Op::Event, WR::Op::End, F).new(fold)
      feed(wire.decoder, shared, frames)
      settle(shared, reply)
    end

    # A whole reply body of an HTTP wire, decoded as its one frame (upstream
    # `driver::decode_body`).
    def self.decode_body(wire : WR, fold : F, body : String, reply : Wire::Reply) forall WR, F
      decode_frames(wire, fold, [HttpClient::WireFrame.text(body)], reply)
    end
  end
end

require "./driver/model"
require "./driver/erased_model"
require "./driver/dyn_model"
require "./driver/http_transport"
require "./driver/step"
require "./driver/steps"
require "./driver/local"
