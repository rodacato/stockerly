# This configuration file will be evaluated by Puma. The top-level methods that
# are invoked here are part of Puma's configuration DSL. For more information
# about methods provided by the DSL, see https://puma.io/puma/Puma/DSL.html.
#
# Puma starts a configurable number of processes (workers) and each process
# serves each request in a thread from an internal thread pool.
#
# You can control the number of workers using ENV["WEB_CONCURRENCY"]. You
# should only set this value when you want to run 2 or more workers. The
# default is already 1. You can set it to `auto` to automatically start a worker
# for each available processor.
#
# The ideal number of threads per worker depends both on how much time the
# application spends waiting for IO operations and on how much you wish to
# prioritize throughput over latency.
#
# As a rule of thumb, increasing the number of threads will increase how much
# traffic a given process can handle (throughput), but due to CRuby's
# Global VM Lock (GVL) it has diminishing returns and will degrade the
# response time (latency) of the application.
#
# The default is set to 3 threads as it's deemed a decent compromise between
# throughput and latency for the average Rails application.
#
# Any libraries that use a connection pool or another resource pool should
# be configured to provide at least as many connections as the number of
# threads. This includes Active Record's `pool` parameter in `database.yml`.
threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)
threads threads_count, threads_count

# Specifies the `port` that Puma will listen on to receive requests; default is 3000.
port ENV.fetch("PORT", 3000)

# Workers (multi-process). Set WEB_CONCURRENCY=2 for small VPS (1-2 GB RAM).
# Each worker is a forked process with its own thread pool.
workers ENV.fetch("WEB_CONCURRENCY", 0)
preload_app! if ENV.fetch("WEB_CONCURRENCY", 0).to_i > 0

# Allow puma to be restarted by `bin/rails restart` command.
plugin :tmp_restart

enabled = ->(name) { %w[1 true yes on].include?(ENV[name].to_s.strip.downcase) }

# Run the Solid Queue supervisor inside of Puma for single-server deployments.
plugin :solid_queue if enabled.("SOLID_QUEUE_IN_PUMA")

# Expose per-worker Puma metrics to Yabeda (scraped at /metrics). Opt-in via
# METRICS_ENABLED + METRICS_TOKEN; only useful clustered, where the control app
# reports stats from every worker.
if enabled.("METRICS_ENABLED") && !ENV["METRICS_TOKEN"].to_s.empty? && ENV.fetch("WEB_CONCURRENCY", 0).to_i.positive?
  activate_control_app
  plugin :yabeda
end

# Specify the PID file. Defaults to tmp/pids/server.pid in development.
# In other environments, only set the PID file if requested.
pidfile ENV["PIDFILE"] if ENV["PIDFILE"]
