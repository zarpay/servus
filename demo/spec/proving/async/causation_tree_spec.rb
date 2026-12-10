# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# The causation tree — service → event → job → service → event → job → service
# =============================================================================
#
# One call of Proving::Async::CallBanners::Service with 1,000 swords leads to:
#
#   CallBanners::Service                         (call)
#   ├── :proving_async_banners_called            (event)
#   │   ├── ProvisionHost::Service               (call, in a job)
#   │   │   └── :proving_async_host_provisioned  (event)
#   │   │       └── SendRaven::Service           (call, in a job)
#   │   ├── SendRaven::Service                   (call, in a job, 5 minutes on)
#   │   └── SendRaven::Service                   (call, in a job, at the end of the Long Night)
#   └── :host_assembled_event                    (event)
#       └── SendRaven::Service                   (call, in a job)
#
# Every call's call.servus notification has its id and its causation_id, and
# every event's metadata has the same. An app that writes them down (to a log,
# a tracer, an audit table) can rebuild this tree. These examples rebuild it
# from what the notifications and Bus.subscribe_all said, and nothing else.
RSpec.describe "Proving::Async causation tree" do
  let(:house) { create(:house, name: "Umber") }

  # A node of the tree: a call (labelled with the service's name) or an
  # event (labelled with its name).
  def nodes_of(calls, events)
    node = ProvingAsyncHelpers::TreeNode
    calls.map { |call| node.new(call.id, call.causation_id, call.correlation_id, call.service.name) } +
      events.map { |event| node.new(event.metadata.id, event.metadata.causation_id, event.metadata.correlation_id, event.name) }
  end

  # The tree under each root, as [label, [children...]], children sorted so
  # the shape does not depend on the order jobs ran in.
  def tree(nodes)
    children = nodes.group_by(&:causation_id)
    build = lambda do |node|
      [node.label, (children[node.id] || []).map(&build).sort_by(&:to_s)]
    end
    (children[nil] || []).map(&build)
  end

  def record_everything(&block)
    calls = nil
    events = record_events { calls = record_calls(&block) }
    nodes_of(calls, events)
  end

  let(:expected_tree) do
    [
      ["Proving::Async::CallBanners::Service", [
        [:host_assembled_event, [
          ["Proving::Async::SendRaven::Service", []]
        ]],
        [:proving_async_banners_called, [
          ["Proving::Async::ProvisionHost::Service", [
            [:proving_async_host_provisioned, [
              ["Proving::Async::SendRaven::Service", []]
            ]]
          ]],
          ["Proving::Async::SendRaven::Service", []],
          ["Proving::Async::SendRaven::Service", []]
        ]]
      ]]
    ]
  end

  describe "with perform_enqueued_jobs" do
    let(:nodes) do
      record_everything do
        perform_enqueued_jobs { Proving::Async::CallBanners::Service.call(house_id: house.id, swords: 1_000) }
      end
    end

    it "rebuilds the whole tree from the causation ids" do
      expect(tree(nodes)).to eq(expected_tree)
    end

    it "has one root, the call nothing caused" do
      expect(nodes.select { |node| node.causation_id.nil? }.map(&:label)).to eq(["Proving::Async::CallBanners::Service"])
    end

    it "shares one correlation id across every call and event" do
      expect(nodes.map(&:correlation_id).uniq.size).to eq(1)
    end

    it "gives every call and event an id of its own" do
      expect(nodes.map(&:id).uniq.size).to eq(nodes.size)
    end

    it "leaves no cause pointing outside the tree" do
      ids = nodes.map(&:id)

      expect(nodes.map(&:causation_id).compact - ids).to be_empty
    end
  end

  describe "with the jobs run one by one, from JSON, as a queue backend runs them" do
    it "rebuilds the same tree" do
      nodes = record_everything do
        Proving::Async::CallBanners::Service.call(house_id: house.id, swords: 1_000)

        until enqueued_jobs.empty?
          job = enqueued_jobs.shift
          execute_as_a_worker_would(job)
        end
      end

      expect(tree(nodes)).to eq(expected_tree)
    end
  end

  describe "in Servus.with_context" do
    it "keeps the given correlation id and actor down every branch" do
      calls = nil
      events = record_events do
        calls = record_calls do
          Servus.with_context(actor: "gid://demo/House/#{house.id}", correlation_id: "the-great-muster") do
            perform_enqueued_jobs { Proving::Async::CallBanners::Service.call(house_id: house.id, swords: 1_000) }
          end
        end
      end
      actors = events.map { |event| event.metadata.actor }

      expect((calls.map(&:correlation_id) + events.map { |event| event.metadata.correlation_id }).uniq)
        .to eq(["the-great-muster"])
      expect(actors.uniq).to eq(["gid://demo/House/#{house.id}"])
    end
  end

  # POST /proving/async/musters: the controller calls CallBanners in the
  # app's default context. The request id is the correlation id of the tree,
  # and the acting house its actor, in the jobs as well as the request.
  describe "from a request", type: :request do
    def post_muster(**params)
      post "/proving/async/musters",
           params: { house_id: house.id, swords: 1_000 }.merge(params),
           headers: { "X-House-Id" => house.id.to_s, "X-Request-Id" => "req-umber" },
           as: :json
    end

    it "accepts the muster" do
      post_muster

      expect(response).to have_http_status(:accepted)
      expect(response.parsed_body["muster"]).to eq("house_id" => house.id, "swords" => 1_000, "banners" => 10)
    end

    it "rebuilds the same tree, correlated by the request id, after the jobs run" do
      nodes = record_everything do
        post_muster
        perform_enqueued_jobs
        perform_enqueued_jobs
      end

      expect(tree(nodes)).to eq(expected_tree)
      expect(nodes.map(&:correlation_id).uniq).to eq(["req-umber"])
    end

    it "gives every event the acting house and the request's attributes" do
      events = record_events do
        post_muster
        perform_enqueued_jobs
        perform_enqueued_jobs
      end

      expect(events.map { |event| [event.metadata.actor, event.metadata.attributes] }.uniq)
        .to eq([[house.to_global_id.to_s, { via: "api" }]])
    end

    it "emits the error! event and answers with the failure for an attainted house" do
      house.update!(attainted: true)

      expect { post_muster }.to emit_event(:proving_async_muster_forbidden)
        .with_metadata(hash_including(correlation_id: "req-umber", actor: house.to_global_id.to_s))
      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body.dig("error", "code")).to eq("proving_async.banners_forbidden")
    end

    it "answers a refused muster with the failure, its event already emitted" do
      expect { post_muster(swords: 2) }.to emit_event(:proving_async_muster_refused)
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  # ---------------------------------------------------------------------------
  # An event emitted outside any call or context
  # ---------------------------------------------------------------------------
  #
  # A scheduled job (AuditVaultsJob in this app), a rake task or the console
  # calls SomeEvent.emit with no context around it. The event's metadata gets
  # a new correlation id. Its reactions should carry it, and the event as
  # their cause.
  describe "SomeEvent.emit outside any context" do
    def emit_and_run
      nodes = record_everything do
        Proving::Async::HostAssembledEvent.emit(house_id: house.id, message: "Assembled")
        perform_enqueued_jobs
      end
      event = nodes.find { |node| node.label == :host_assembled_event }
      call = nodes.find { |node| node.label == "Proving::Async::SendRaven::Service" }
      [event, call]
    end

    it "gives the event a correlation id and no cause" do
      event, = emit_and_run

      expect(event.correlation_id).to be_present
      expect(event.causation_id).to be_nil
    end

    it "makes the event the cause of its reaction's call" do
      pending "gem bug: the job carries no correlation id, so the worker drops the carried context and the event as cause"

      event, call = emit_and_run

      expect(call.causation_id).to eq(event.id)
    end

    it "keeps the event's correlation id in its reaction's call" do
      pending "gem bug: Bus#enqueue_reactions sets only causation_id, not the event's correlation_id"

      event, call = emit_and_run

      expect(call.correlation_id).to eq(event.correlation_id)
    end

    # What happens today: the job carries the event's id as its cause but no
    # correlation id. The worker takes a context with no correlation id for
    # none at all, and runs the default context instead.
    it "enqueues the reaction with the event as its cause but no correlation id" do
      Proving::Async::HostAssembledEvent.emit(house_id: house.id, message: "Assembled")

      expect(enqueued_jobs.sole["servus_context"]).to include("correlation_id" => nil, "causation_id" => be_present)
    end

    # In a context, the same emit links up: the context gives the jobs a
    # correlation id to carry.
    it "links up inside Servus.with_context" do
      nodes = record_everything do
        Servus.with_context(correlation_id: "audit") do
          Proving::Async::HostAssembledEvent.emit(house_id: house.id, message: "Assembled")
        end
        perform_enqueued_jobs
      end

      expect(tree(nodes)).to eq([[:host_assembled_event, [["Proving::Async::SendRaven::Service", []]]]])
      expect(nodes.map(&:correlation_id).uniq).to eq(["audit"])
    end
  end
end
