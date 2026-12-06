# frozen_string_literal: true

require 'spec_helper'
require 'active_job'

require 'servus/extensions/async/ext'

RSpec.describe Servus::Extensions::Async::Job, type: :job do
  before { Servus::Base.extend(Servus::Extensions::Async::Call) }

  let(:job) { AsyncEmailService.servus_job_class.new }

  it 'invokes its bound service with the given arguments' do
    expect(AsyncEmailService).to receive(:call).with(
      a: 1,
      b: 2
    ).and_return(Servus::Response.new)

    job.perform(
      a: 1,
      b: 2
    )
  end

  it 'refuses a service that streams, since nothing in a job reads the stream' do
    stream = Servus::Stream.new(AsyncEmailService) { |out| out << 1 }
    allow(AsyncEmailService).to receive(:call).and_return(Servus::Response.new(data: stream))

    expect { job.perform }
      .to raise_error(Servus::Extensions::Async::Errors::StreamNotReadError, /AsyncEmailService returned a stream/)
  end

  it 'carries a reference back to the service it runs' do
    expect(AsyncEmailService.servus_job_class.servus_service).to eq(AsyncEmailService)
  end
end
