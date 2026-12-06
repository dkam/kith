source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4", ">= 8.1.4.1"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use sqlite3 as the database for Active Record
gem "sqlite3", ">= 2.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Use Tailwind CSS [https://github.com/rails/tailwindcss-rails]
gem "tailwindcss-rails"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_queue"
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
# json 3.x changes JSON.parse's arity in a way Active Support 8.1 does not yet
# handle (ActiveSupport::JSON.decode raises ArgumentError). Ruby 4.0 ships 3.x
# as a default gem, so pin it until Rails catches up.
gem "json", "~> 2.7"

gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", "~> 2.3"
# image_processing 2 no longer requires it. Not at boot: a job that never
# touches an image (CI's importmap audit) runs where libvips is not installed.
gem "ruby-vips", "~> 2.3", require: false

# Rich text editor for Action Text, built on Lexical [https://lexxy.dev]
gem "lexxy", "~> 0.9.32"

# Optional error reporting. Inert unless SENTRY_DSN is set — see ErrorReport,
# which decides what is allowed to leave the instance in a crash report.
gem "sentry-rails"
# The official Ruby MCP SDK, for the per-member endpoint an agent connects to
# [https://github.com/modelcontextprotocol/ruby-sdk]
gem "mcp", "~> 1.5"
# Reads a member's Strava account export, entry by entry and without
# extracting it — see StravaExport [https://github.com/rubyzip/rubyzip]
gem "rubyzip", "~> 3.6"

# The QR code on the two-factor setup page. Pure Ruby, and it draws the SVG
# itself — the secret is never handed to anybody else's server to render.
gem "rqrcode", "~> 3.1"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"
end
# Parses activities.csv in a Strava export. A bundled gem since Ruby 3.4, so it
# has to be named here for `require "csv"` to work under Bundler.
gem "csv", "~> 3.3"
