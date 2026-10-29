require "../spec_helper"

# A local HTTP server for transport specs: it binds an ephemeral loopback port,
# serves the handler in a fiber, and records every request it was handed.
# `start` answers nil when the sandbox forbids binding, so a spec can skip.
class LocalSpecServer
  # One request the server answered.
  record Request,
    method : String,
    path : String,
    headers : HTTP::Headers,
    body : String

  getter requests : Array(Request)
  # The root the client addresses, `http://127.0.0.1:<port>`.
  getter base_url : String

  def self.start(&handler : HTTP::Server::Context -> Nil) : self?
    new(handler)
  rescue ex : Socket::BindError
    raise ex unless ex.message.try(&.includes?("Operation not permitted"))

    nil
  end

  private def initialize(handler : HTTP::Server::Context -> Nil)
    @requests = [] of Request
    @server = HTTP::Server.new do |context|
      @requests << Request.new(
        context.request.method,
        context.request.path,
        context.request.headers.dup,
        context.request.body.try(&.gets_to_end) || "",
      )
      handler.call(context)
    end
    address = @server.bind_tcp("127.0.0.1", 0)
    @base_url = "http://127.0.0.1:#{address.port}"
    spawn { @server.listen }
  end

  def close : Nil
    @server.close
  end
end
