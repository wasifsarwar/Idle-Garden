#!/usr/bin/env ruby
# Run the release's shell checks on a private copy of the working tree.
require "fileutils"
require "open3"
require "socket"
require "tmpdir"
require "yaml"

ROOT = File.expand_path("..", __dir__)
WORKFLOW = YAML.safe_load(File.read(File.join(ROOT, ".github/workflows/garden.yml")), aliases: true)
JOBS = WORKFLOW.fetch("jobs")
PINS = WORKFLOW.fetch("env")
SCENARIOS = {
  "garden" => JOBS.fetch("garden").fetch("strategy").fetch("matrix").fetch("scenario"),
  "accounts" => JOBS.fetch("accounts").fetch("strategy").fetch("matrix").fetch("scenario"),
  "profile" => JOBS.fetch("profile").fetch("strategy").fetch("matrix").fetch("include").map { |row| row.fetch("suite") }
}
TARGETS = %w[quick wallet full] + SCENARIOS.flat_map { |job, names| names.map { |name| "#{job}/#{name}" } }

def godot_binary
  candidates = [ENV["GODOT"], *ENV.fetch("PATH").split(File::PATH_SEPARATOR).map { |d| File.join(d, "godot") },
                File.join(ROOT, ".local-ci/godot"), "/Applications/Godot.app/Contents/MacOS/Godot"]
  binary = candidates.compact.find { |path| File.file?(path) && File.executable?(path) }
  version = PINS.fetch("GODOT_VERSION")
  abort "Set GODOT to your Godot #{version} executable and install its web export templates." unless binary
  binary = File.realpath(binary)
  output, status = Open3.capture2e(binary, "--version")
  abort "Expected Godot #{version}, found #{output.strip} at #{binary}." unless status.success? && output.start_with?(version + ".")
  binary
end

def require_ports(ports)
  ports.uniq.each do |port|
    begin
      TCPServer.open("127.0.0.1", port) { }
    rescue SystemCallError, SocketError => error
      abort "Blocked before integration tests: cannot listen on 127.0.0.1:#{port} (#{error.message})."
    end
  end
end

def command(env, *args)
  return if system(env, *args)
  abort "Local preflight failed: #{args.first} exited with #{$?.exitstatus || 'a signal'}."
end

def step(env, job, id)
  definition = JOBS.fetch(job).fetch("steps").find { |entry| entry["id"] == id }
  abort "Missing workflow step #{job}/#{id}." unless definition
  missing = definition.fetch("env", {}).keys - env.keys
  abort "Local step #{job}/#{id} needs an environment mapping for #{missing.join(', ')}." unless missing.empty?
  script = definition.fetch("run")
  abort "Step #{job}/#{id} needs a GitHub expression evaluated locally." if script.include?("${{")
  puts "\n== #{job} / #{definition.fetch('name', id)} =="
  command(env, "bash", "-eo", "pipefail", "-c", script)
end

# Prefer the CI JDK when installed. Honor an explicit JAVA_HOME from the shell.
def select_java(env)
  homes = [ENV["JAVA_HOME"], "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home",
           "/usr/local/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home"]
  if File.executable?("/usr/libexec/java_home")
    home, status = Open3.capture2e("/usr/libexec/java_home", "-F", "-v", "21")
    homes << home.strip if status.success?
  end
  homes += ["/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home",
            "/usr/local/opt/openjdk/libexec/openjdk.jdk/Contents/Home"]
  home = homes.compact.find { |path| File.executable?(File.join(path, "bin/java")) }
  if home
    env["JAVA_HOME"] = home
    env["PATH"] = File.join(home, "bin") + File::PATH_SEPARATOR + env.fetch("PATH")
  end
  version, status = Open3.capture2e(env, "java", "-version")
  abort "Start with a working JDK for the Firebase emulators. Actions uses Java 21." unless status.success?
  puts "Local emulator JDK: #{version.lines.first.strip} (Actions uses Java 21)"
rescue Errno::ENOENT
  abort "Install a JDK for the Firebase emulators. Actions uses Java 21."
end

def run_checks(env, target)
  step(env, "native", "packaging")
  step(env, "wallet", "cloud_suites")
  step(env, "native", "native_suites")
  step(env, "build", "export_game")
  return if target == "quick"

  selected = SCENARIOS.transform_values { |names| target == "full" ? names : [] }
  if target.include?("/")
    family, name = target.split("/", 2)
    selected[family] = [name]
  end

  wallet = %w[wallet full].include?(target)
  ports = []
  ports += [8080, 9099] if wallet || !selected["accounts"].empty?
  ports << 8000 unless (selected["accounts"] + selected["garden"]).empty?
  ports << 8280 unless (selected["profile"] - ["startup"]).empty?
  ports << 0 if selected["profile"].include?("startup") # Startup listens on a free ephemeral port.
  require_ports(ports)

  select_java(env) if wallet || !selected["accounts"].empty?
  step(env, "wallet", "wallet_rules") if wallet
  return if target == "wallet"
  step(env, "build", "bundle_accounts")
  if selected["profile"].empty?
    command(env, "bash", "tools/ci/prepare-profile.sh", "controls")
  else
    step(env, "build", "fixtures")
  end
  FileUtils.mkdir_p("artifact")
  command(env, "tar", "-cf", "artifact/artifact.tar", "-C", "web", ".")

  selected["garden"].each { |s| step(env.merge("SCENARIO" => s), "garden", "play_garden") }
  selected["accounts"].each { |s| step(env.merge("SCENARIO" => s), "accounts", "play_accounts") }
  selected["profile"].each { |s| step(env.merge("SUITE" => s), "profile", "measure_browser") }
end

target = ARGV.fetch(0, "full")
if ARGV.length > 1 || !TARGETS.include?(target)
  puts "Usage: ruby tools/preflight.rb [#{TARGETS.join(' | ')}]"
  exit(%w[-h --help].include?(target) ? 0 : 2)
end

$stdout.sync = true
godot = godot_binary
Dir.mktmpdir("sprout-preflight-") do |work|
  # A clean import and export catch missing resources and stale generated files.
  %w[game cloud tools].each do |name|
    FileUtils.mkdir_p(File.join(work, name))
    Dir.children(File.join(ROOT, name)).reject { |entry| %w[.godot __pycache__].include?(entry) }.each do |entry|
      FileUtils.cp_r(File.join(ROOT, name, entry), File.join(work, name))
    end
  end
  FileUtils.cp(File.join(ROOT, "firebase.json"), work)
  bin = File.join(work, "bin")
  runner = File.join(work, "runner")
  FileUtils.mkdir_p([bin, runner])
  FileUtils.ln_s(godot, File.join(bin, "godot"))
  env = PINS.merge("GODOT" => godot, "PATH" => bin + File::PATH_SEPARATOR + ENV.fetch("PATH"),
                   "RUNNER_TEMP" => runner, "TMPDIR" => runner, "GH_TOKEN" => nil,
                   "GITHUB_API_URL" => "https://api.github.com", "GITHUB_REPOSITORY" => "wasifsarwar/Idle-Garden")
  puts "Sprout Idle Garden local preflight: #{target} (Godot #{PINS.fetch('GODOT_VERSION')})"
  Dir.chdir(work) { run_checks(env, target) }
end
puts "\nPassed local preflight: #{target}."
