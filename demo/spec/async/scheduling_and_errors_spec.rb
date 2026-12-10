# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Scheduling a job, and what call_async refuses
# =============================================================================
#
# Features exercised:
#   - .set(...).call_async scheduling options: priority:, wait_until:, and
#     an option set refuses
#   - .call_async from a rake task
#   - Job classes for a base service and its subclasses
#   - The errors of call_async: JobNameConflictError, JobEnqueueError, and the
#     ones it lets through unchanged
#
# spec/async/call_async_spec.rb covers the generated job, the `async` DSL and
# the queue: and wait: options.
RSpec.describe "scheduling and refusing jobs" do
  let(:house) { create(:house) }

  # A job constant exists once its service has loaded. See call_async_spec.rb.
  before { Ravens::BroadcastDecree::Service }

  def dispatch_later(**options)
    Ravens::DispatchMessage::Service.set(**options).call_async(house_id: house.id, message: "Hello")
  end

  describe "scheduling options" do
    it "sets a priority with priority:" do
      expect { dispatch_later(priority: 7) }
        .to have_enqueued_job(Ravens::DispatchMessage::ServiceJob).at_priority(7)
    end

    it "schedules for a time with wait_until:" do
      dawn = 1.day.from_now.beginning_of_day

      expect { dispatch_later(wait_until: dawn) }
        .to have_enqueued_job(Ravens::DispatchMessage::ServiceJob).at(dawn)
    end

    it "takes several options in one set" do
      freeze_time do
        expect { dispatch_later(queue: :night_ravens, priority: 1, wait: 5.minutes) }
          .to have_enqueued_job(Ravens::DispatchMessage::ServiceJob)
          .on_queue("night_ravens").at_priority(1).at(5.minutes.from_now)
      end
    end

    it "keeps every scheduling option out of the service's arguments" do
      expect { dispatch_later(priority: 7, wait: 1.minute, queue: :night_ravens) }
        .to have_enqueued_job(Ravens::DispatchMessage::ServiceJob).with(house_id: house.id, message: "Hello")
    end

    it "refuses an option ActiveJob does not schedule by" do
      expect { dispatch_later(job_options: { queue: :night_ravens }) }
        .to raise_error(ArgumentError, /unknown scheduling option :job_options/)
    end
  end

  describe "call_async from a rake task" do
    it "enqueues the service's job with the task's arguments" do
      expect { run_task("ravens:decree", house.id.to_s, "The king is dead") }
        .to have_enqueued_job(Ravens::BroadcastDecree::ServiceJob)
        .with(house_id: house.id, message: "The king is dead")
    end
  end

  # ---------------------------------------------------------------------------
  # Job classes follow the service classes
  # ---------------------------------------------------------------------------
  describe "a base service's job" do
    # The job is named after the class, whatever the class is called.
    it "is named after the base service" do
      expect(Ravens::CourierService.servus_job_class.name).to eq("Ravens::CourierServiceJob")
    end

    it "is the superclass of each subclass's job" do
      expect(Ravens::BroadcastDecree::ServiceJob.ancestors)
        .to include(Ravens::CourierServiceJob, Servus::Extensions::Async::Job)
    end

    it "hands its queue and priority down" do
      expect(Ravens::BroadcastDecree::ServiceJob.queue_name).to eq("couriers")
      expect(Ravens::BroadcastDecree::ServiceJob.priority).to eq(2)
    end

    # Every service in the app descends from ApplicationService, so every job
    # descends from ApplicationServiceJob. Only couriers pass through
    # Ravens::CourierServiceJob.
    it "is not an ancestor of a job outside its family" do
      expect(Ravens::DispatchMessage::ServiceJob.superclass).to eq(ApplicationServiceJob)
      expect(Ravens::DispatchMessage::ServiceJob.queue_name).to eq("ravens")
    end
  end

  # ---------------------------------------------------------------------------
  # Errors
  # ---------------------------------------------------------------------------
  describe "a job name the application already uses" do
    # `Heralds::ServiceJob` exists before `Heralds::Service` is defined, and
    # is not a Servus job. Servus leaves it alone, so the generated job has no
    # name and no worker could find it.
    let(:service) do
      stub_const("Heralds", Module.new)
      stub_const("Heralds::ServiceJob", Class.new(ApplicationJob))
      stub_const("Heralds::Service", Class.new(ApplicationService) do
        schema arguments: {
          type: "object",
          properties: {
            message: { "type" => "string" }
          }
        }

        def call = success
      end)
    end

    it "is left as the application defined it" do
      service

      expect(Heralds::ServiceJob.superclass).to eq(ApplicationJob)
    end

    it "makes call_async raise" do
      expect { service.call_async(message: "Hear ye") }
        .to raise_error(Servus::Extensions::Async::Errors::JobNameConflictError,
                        /Heralds::ServiceJob is already defined by the application/)
    end

    it "does not stop the service from being called" do
      expect(service.call(message: "Hear ye")).to be_service_success
    end
  end

  describe "a job that cannot be enqueued" do
    # ActiveJob cannot serialize an arbitrary object. Servus wraps whatever
    # the enqueue raised and names the service.
    it "raises JobEnqueueError" do
      expect { Ravens::DispatchMessage::Service.call_async(house_id: house.id, message: "Hello", destination: Object.new) }
        .to raise_error(Servus::Extensions::Async::Errors::JobEnqueueError,
                        /Failed to enqueue async job for Ravens::DispatchMessage::Service/)
    end

    it "shares a parent class with the other async errors" do
      expect(Servus::Extensions::Async::Errors::JobEnqueueError.superclass)
        .to eq(Servus::Extensions::Async::Errors::AsyncError)
      expect(Servus::Extensions::Async::Errors::JobNameConflictError.superclass)
        .to eq(Servus::Extensions::Async::Errors::AsyncError)
    end
  end

  # Under an inline adapter the service runs inside call_async. What it raises
  # is the service's own error, not an enqueueing error, so it is not wrapped.
  describe "errors that pass through unchanged", :inline_jobs do
    it "re-raises a Servus::Failure from error!" do
      expect { Ravens::DispatchMessage::Service.call_async(house_id: house.id, message: "Hello", destination: "beyond_the_wall") }
        .to raise_service_failure(:"ravens.beyond_the_wall")
    end

    it "re-raises a validation error" do
      expect { Ravens::DispatchMessage::Service.call_async(house_id: "one", message: "Hello") }
        .to raise_error(Servus::InvalidArgumentsError)
    end
  end
end
