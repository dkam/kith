require "test_helper"

class InvitesTaskTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("kith:invites")
  end

  teardown { Rake::Task["kith:invites"].reenable }

  def run_task
    capture_io { Rake::Task["kith:invites"].invoke }.first
  end

  test "the door and the members come from the census the admin page reads" do
    Instance.current.update!(member_cap: 40)
    census = Instance::Census.new

    assert_match(/\A#{Regexp.escape(census.door)}\nMembers:   #{census.members_against_cap}\n\n/, run_task)
  end

  test "it still lists everyone's allowance, which the page never does" do
    assert_match(/@alice\s+\d+ of \d+ left/, run_task)
  end
end
