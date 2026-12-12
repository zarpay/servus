[![Docs](https://img.shields.io/badge/docs-zarpay.github.io%2Fservus-blue)](https://zarpay.github.io/servus)
[![Gem Version](https://badge.fury.io/rb/servus.svg)](https://badge.fury.io/rb/servus)
[![CI](https://github.com/zarpay/servus/actions/workflows/main.yml/badge.svg)](https://github.com/zarpay/servus/actions/workflows/main.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Ruby](https://img.shields.io/badge/ruby-%3E%3D%203.3-red.svg)](https://www.ruby-lang.org)
[![Rails](https://img.shields.io/badge/activesupport-%3E%3D%208.1-red.svg)](https://rubyonrails.org)

# Servus

A disciplined service-object pattern for Ruby and Rails.

Most mature Rails apps grow a `services/` directory. Servus gives each service the same shape — one entrypoint, one response object, and opt-in layers for validation, guards, events, and async.

## Documentation

Full documentation at **[zarpay.github.io/servus](https://zarpay.github.io/servus)**

Coming from 1.x? Read [Upgrading to 2.0](https://zarpay.github.io/servus/getting-started/upgrading).

## Quick Start

Add to your Gemfile:

```ruby
gem 'servus'
```

```bash
bundle install
```

Set it up — a starter [code catalog](https://zarpay.github.io/servus/features/code-catalog) and an initializer:

```bash
rails g servus:install
```

Generate a service:

```bash
rails g servus:service treasury/transfer_gold from_account to_account gold_dragons
```

Write the service:

```ruby
module Treasury
  module TransferGold
    class Service < Servus::Base
      schema arguments: {
        type: "object",
        required: ["from_account", "to_account", "gold_dragons"],
        properties: {
          from_account: { type: "object" },
          to_account: { type: "object" },
          gold_dragons: { type: "integer", minimum: 1 }
        }
      }

      def call
        from_account.withdraw!(gold_dragons)
        to_account.deposit!(gold_dragons)

        complete(
          transferred: gold_dragons,
          from_balance: from_account.balance,
          to_balance: to_account.balance
        )
      end
    end
  end
end
```

Call it:

```ruby
result = Treasury::TransferGold::Service.call(
  from_account: crown_account,
  to_account: night_watch_account,
  gold_dragons: 50
)

result.completed?        # => true
result.data.transferred  # => 50
result.data.from_balance # => 950
result.data.to_balance   # => 550
```

## Features

- **Schema validation** — JSON Schema for arguments, results, declines, streams, and event payloads
- **Complete and decline** — a service completes with data or declines with a code and kind from a YAML catalog; `error!` and `rescue_from` handle exceptions
- **Guards** — reusable precondition checks that decline with a catalog code
- **Streaming** — return a stream of values, sent as a response body or server-sent events
- **Events** — decouple follow-up work from the service that triggered it
- **Async execution** — `.call_async` runs the same service through ActiveJob
- **Lazy resolvers** — accept an instance or an ID, resolve on first access
- **Context** — one actor and correlation id across services, events, and jobs
- **Logging and instrumentation** — call, outcome, and duration log lines, written from ActiveSupport notifications
- **Testing** — RSpec matchers and Minitest assertions
- **Rails integration** — controller helpers, generators, a RuboCop plugin, autoloading via Railtie

## Repository layout

| Directory | What it is | How to work on it |
| --- | --- | --- |
| [`gem/`](gem) | The library. Everything published to RubyGems. | `cd gem && bundle exec rake` |
| [`site/`](site) | VitePress source for the documentation. | `cd site && npm run dev` |
| [`demo/`](demo) | A Rails app that uses every feature, annotated to be read. | `cd demo && bundle exec rspec` |

`demo/` path-pins the gem, so its suite runs against the working tree on every pull request. [`demo/README.md`](demo/README.md) has a reading order that maps each feature to the file that shows it.

## Requirements

- Ruby >= 3.3
- ActiveSupport >= 8.1
- Rails integration is automatic via Railtie; core works in any Ruby application

## License

[MIT](LICENSE.txt)
