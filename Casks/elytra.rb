require "download_strategy"

# Downloads the private GitHub release asset. Token lookup happens at download
# time because Homebrew hides credentials while the cask file is loading.
class ElytraGitHubReleaseDownloadStrategy < CurlDownloadStrategy
  def initialize(url, name, version, **meta)
    @release_url = url
    super
  end

  private

  def resolve_url_basename_time_file_size(url, timeout: nil)
    asset = github_asset
    [
      asset.fetch("url"),
      asset.fetch("name"),
      Time.parse(asset.fetch("updated_at")),
      asset.fetch("size"),
    ]
  end

  def _fetch(url:, resolved_url:, timeout:)
    headers = ["Accept: application/octet-stream"]
    token = github_token
    headers << "Authorization: Bearer #{token}" if token
    curl_download(
      resolved_url,
      to:          temporary_path,
      try_partial: true,
      timeout:     timeout,
      header:      headers,
    )
  end

  def github_asset
    require "json"
    require "net/http"
    require "uri"

    uri = URI("https://api.github.com/repos/panav2077/Elytra/releases/tags/#{release_tag}")
    request = Net::HTTP::Get.new(uri)
    request["Accept"] = "application/vnd.github+json"
    request["User-Agent"] = "Elytra-Homebrew"
    token = github_token
    request["Authorization"] = "Bearer #{token}" if token

    response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true) do |http|
      http.request(request)
    end
    unless response.is_a?(Net::HTTPSuccess)
      raise CurlDownloadStrategyError, "Could not read the Elytra GitHub release (HTTP #{response.code})."
    end

    release = JSON.parse(response.body)
    asset = release.fetch("assets").find { |item| item["name"] == "Elytra-Mac.dmg" }
    raise CurlDownloadStrategyError, "Elytra-Mac.dmg is missing from the GitHub release." unless asset

    asset
  end

  def release_tag
    match = @release_url.match(%r{/releases/download/(v[^/]+)/})
    raise CurlDownloadStrategyError, "Could not read the Elytra release tag." unless match

    match[1]
  end

  def github_token
    env_token = ENV["HOMEBREW_GITHUB_API_TOKEN"].to_s.strip
    return env_token unless env_token.empty?

    gh_token
  end

  def gh_token
    gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "gh"].find { |path| path == "gh" || File.executable?(path) }
    token = `#{gh} auth token 2>/dev/null`.strip
    token.empty? ? nil : token
  rescue StandardError
    nil
  end
end

cask "elytra" do
  version "0.1.0"
  sha256 "45f32be8af2db629be44f6cf39cc74496d3f352a9603b1a9f34b43ddfce1bd37"

  url "https://github.com/panav2077/Elytra/releases/download/v#{version}/Elytra-Mac.dmg",
      using: ElytraGitHubReleaseDownloadStrategy
  name "Elytra"
  desc "College study app that turns notes and homework into lessons"
  homepage "https://github.com/panav2077/Elytra"

  depends_on arch: :arm64

  app "Elytra.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/Elytra.app"]
  end

  caveats <<~EOS
    Elytra is distributed from a private GitHub repository.
    If the download fails, sign in with GitHub CLI or set HOMEBREW_GITHUB_API_TOKEN.
  EOS
end
