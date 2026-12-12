using System.Net;
using MistriaTogether.Relay.Update;

namespace MistriaTogether.Relay.Tests;

public sealed class GitHubUpdatesTests : IDisposable
{
    const string Base = "https://github.com/o/r/releases/latest/download/";
    readonly UpdateFixture _f = new();
    readonly UpdateStore _store;
    readonly List<Uri> _asked = [];

    public GitHubUpdatesTests() => _store = new UpdateStore(_f.Dir("mp"));

    public void Dispose() => _f.Dispose();

    /// <summary>A GitHub stand-in: each asset redirects once to <paramref name="cdn"/>, which serves the bytes.</summary>
    sealed class FakeGitHub(Func<Uri, HttpResponseMessage> answer) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct) => Task.FromResult(answer(request.RequestUri!));
    }

    GitHubUpdates Make(byte[] offer, byte[] bundle, string cdn = "https://release-assets.githubusercontent.com/x/")
    {
        var handler = new FakeGitHub(uri =>
        {
            _asked.Add(uri);
            if (uri.Host == "github.com")
                return new HttpResponseMessage(HttpStatusCode.Found) { Headers = { Location = new Uri(cdn + uri.Segments[^1] + "?sig=1") } };
            var bytes = uri.AbsolutePath.EndsWith(GitHubUpdates.OfferAsset) ? offer : bundle;
            return new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(bytes) };
        });
        return new GitHubUpdates(_store, _f.PublicKey, Base, handler, freeBytes: _ => long.MaxValue, log: _ => { });
    }

    static byte[] HeaderOf(byte[] bundle) => bundle[..UpdateBundle.HeaderLength(bundle)];

    [Fact]
    public async Task Stages_a_newer_bundle_through_the_github_redirect()
    {
        var bundle = File.ReadAllBytes(_f.QuickBundle(5));

        var result = await Make(HeaderOf(bundle), bundle).CheckAsync(default);

        Assert.StartsWith("staged seq 5", result);
        Assert.Equal(5, _store.Staged!.Seq);
        Assert.Equal("staged", _store.Status!["state"]!.GetValue<string>());
        Assert.False(File.Exists(Path.Combine(_store.GitHubDir, "bundle.part")));
    }

    [Fact]
    public async Task Does_not_download_the_bundle_when_the_offer_is_not_newer()
    {
        var bundle = File.ReadAllBytes(_f.QuickBundle(5));
        _store.SetInstalled(new InstalledUpdate(5, "9.0.0", "x"));

        Assert.Equal("up to date", await Make(HeaderOf(bundle), bundle).CheckAsync(default));
        Assert.DoesNotContain(_asked, u => u.AbsolutePath.EndsWith(GitHubUpdates.BundleAsset));
    }

    [Fact]
    public async Task Does_not_fetch_a_bundle_again_that_the_installer_is_done_with()
    {
        var bundle = File.ReadAllBytes(_f.QuickBundle(5, dryRun: true));
        var github = Make(HeaderOf(bundle), bundle);
        await github.CheckAsync(default);
        var id = _store.Staged!.Id;
        _store.Exhaust(id); // what the installer does after a dry run
        _store.ClearStaged(id);
        _asked.Clear();

        Assert.Contains("tried here already", await github.CheckAsync(default));
        Assert.DoesNotContain(_asked, u => u.AbsolutePath.EndsWith(GitHubUpdates.BundleAsset));
    }

    [Fact]
    public void Does_not_replace_a_newer_bundle_staged_meanwhile()
    {
        var newer = _f.QuickBundle(6);
        var newerId = UpdateBundle.HashFile(newer);
        Directory.CreateDirectory(_store.StagedDir);
        File.Copy(newer, _store.StagedBundle(newerId));
        _store.SetStaged(new StagedUpdate(newerId, 6, "9.0.0"));
        var older = _f.QuickBundle(5);

        Assert.False(_store.Stage(older, new StagedUpdate(UpdateBundle.HashFile(older), 5, "9.0.0")));
        Assert.Equal(6, _store.Staged!.Seq);
        Assert.False(File.Exists(older));
    }

    [Fact]
    public async Task A_cut_download_is_not_staged_and_not_counted()
    {
        var bundle = File.ReadAllBytes(_f.QuickBundle(5));

        await Assert.ThrowsAsync<IOException>(() => Make(HeaderOf(bundle), bundle[..^10]).CheckAsync(default));
        Assert.Null(_store.Staged);
        Assert.Equal(0, _store.Attempts("gh-" + Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(HeaderOf(bundle)))));
    }

    [Fact]
    public async Task Refuses_an_offer_signed_with_another_key()
    {
        var bundle = File.ReadAllBytes(_f.QuickBundle(5, seed: _f.OtherSeed));

        Assert.Contains("signature", await Make(HeaderOf(bundle), bundle).CheckAsync(default));
        Assert.Null(_store.Staged);
    }

    [Fact]
    public async Task Refuses_a_bundle_that_is_not_the_one_the_offer_named_and_counts_the_try()
    {
        var offered = File.ReadAllBytes(_f.QuickBundle(5));
        var other = File.ReadAllBytes(_f.QuickBundle(5, payloadBytes: 2001)); // another payload: the same seq and size would pack the same bytes
        Array.Resize(ref other, offered.Length); // same length, so the size limit is not what stops it

        var result = await Make(HeaderOf(offered), other).CheckAsync(default);

        Assert.Contains("refused", result);
        Assert.Null(_store.Staged);
        Assert.Equal(1, _store.Attempts("gh-" + Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(HeaderOf(offered)))));
    }

    [Fact]
    public async Task Refuses_a_body_longer_than_the_signed_header_promises()
    {
        var bundle = File.ReadAllBytes(_f.QuickBundle(5));

        await Assert.ThrowsAsync<InvalidDataException>(() => Make(HeaderOf(bundle), [.. bundle, 0]).CheckAsync(default));
        Assert.Null(_store.Staged);
    }

    [Theory]
    [InlineData("https://evil.example/x/")]
    [InlineData("http://release-assets.githubusercontent.com/x/")]
    [InlineData("https://release-assets.githubusercontent.com:8443/x/")]
    public async Task Follows_redirects_only_to_github_hosts_over_https(string cdn)
    {
        var bundle = File.ReadAllBytes(_f.QuickBundle(5));

        await Assert.ThrowsAsync<InvalidDataException>(() => Make(HeaderOf(bundle), bundle, cdn).CheckAsync(default));
        Assert.DoesNotContain(_asked, u => u.Host != "github.com");
    }
}
