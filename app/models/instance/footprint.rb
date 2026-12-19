# What this Kith is carrying: the files it stores, its four databases, and the
# work waiting in its queue. Worked out when it is asked for and kept nowhere,
# so there is no second copy of any figure to fall out of step with the first.
#
# There are no response times here, and that is deliberate. Kith keeps none,
# and should not grow a metrics system to have them;
# SENTRY_TRACES_SAMPLE_RATE turns tracing on for anyone who wants it.
class Instance::Footprint
  Database = Data.define(:name, :bytes)
  Jobs = Data.define(:ready, :scheduled, :failed)

  # Every blob: photographs and the sizes made from them, avatars, and
  # anything uploaded that nothing has claimed yet, a Strava export among
  # them while it waits for its job.
  def stored_bytes = ActiveStorage::Blob.sum(:byte_size)

  # One for each database this environment names: primary, queue, cache and
  # cable in production, primary alone in the test suite. A file that is not
  # there has no size, rather than a size of zero.
  def databases
    ActiveRecord::Base.configurations.configs_for(env_name: Rails.env).map do |config|
      Database.new(name: config.name, bytes: bytes_on_disk(config.database))
    end
  end

  # Ready, scheduled and failed, from solid_queue's own tables. A failed count
  # that keeps growing is the thing an operator most needs to see. Nil where
  # jobs go through something else, as they do in the test suite.
  def jobs
    return unless ActiveJob::Base.queue_adapter_name == "solid_queue"

    Jobs.new(
      ready: SolidQueue::ReadyExecution.count,
      scheduled: SolidQueue::ScheduledExecution.count,
      failed: SolidQueue::FailedExecution.count
    )
  end

  private
    # SQLite runs in WAL mode, so recent writes sit in the -wal file beside
    # the database until a checkpoint moves them in. Both are on the disk.
    def bytes_on_disk(path)
      file = Rails.root.join(path)
      return unless file.exist?

      [ file, Pathname("#{file}-wal") ].select(&:exist?).sum(&:size)
    end
end
