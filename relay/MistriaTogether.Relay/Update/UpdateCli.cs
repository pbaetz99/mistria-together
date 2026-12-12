namespace MistriaTogether.Relay.Update;

/// <summary>
/// The publisher's side in the relay exe: update-keygen, update-pack, update-verify (used by tools/publish-update.sh).
/// The signing key is a file on the publisher's PC only; update-verify uses the key built into this exe, so a mismatch
/// between key and build is found before anything is offered.
/// </summary>
public static class UpdateCli
{
    public static bool IsMode(string mode) => mode is "update-keygen" or "update-pack" or "update-verify" or "update-fetch";

    public static int Run(string mode, string[] args, TextWriter output, TextWriter error)
    {
        try
        {
            return mode switch
            {
                "update-keygen" => Keygen(args, output),
                "update-pack" => Pack(args, output),
                "update-fetch" => Fetch(args, output),
                _ => Verify(args, output, error),
            };
        }
        catch (Exception ex) when (ex is IOException or InvalidDataException or ArgumentException or UnauthorizedAccessException or FormatException
            or HttpRequestException or OperationCanceledException)
        {
            error.WriteLine($"{mode}: {ex.Message}");
            return 1;
        }
    }

    static string? Opt(string[] args, string name) =>
        Array.IndexOf(args, name) is var i and >= 0 && i + 1 < args.Length ? args[i + 1] : null;

    static string Need(string[] args, string name) => Opt(args, name) ?? throw new ArgumentException($"{name} is required");

    static int Keygen(string[] args, TextWriter output)
    {
        var key = Opt(args, "--key") ?? UpdateKeys.DefaultKeyPath;
        var pub = Convert.ToBase64String(UpdateKeys.Generate(key));
        if (Opt(args, "--public-out") is { } file)
            File.WriteAllText(file, pub + "\n");
        output.WriteLine($"signing key written to {key} (keep it on this PC only)");
        output.WriteLine($"public key: {pub}");
        return 0;
    }

    static int Pack(string[] args, TextWriter output)
    {
        var seed = UpdateKeys.ReadSeed(Opt(args, "--key") ?? UpdateKeys.DefaultKeyPath);
        var momi = new BundleMomi(Need(args, "--momi-version"), Need(args, "--momi-file"), Need(args, "--momi-url"), Need(args, "--momi-sha256"));
        var format = Opt(args, "--format") ?? "relay";
        string id;
        if (format == "native")   // the net part's bundle: mod folder, net DLL, loader DLL (both optional), abi
            id = UpdateBundle.PackNative(seed, Need(args, "--mod"), Opt(args, "--net"), Opt(args, "--loader"), long.Parse(Need(args, "--seq")),
                Need(args, "--version"), Opt(args, "--commit") ?? "", args.Contains("--dry-run"), int.Parse(Need(args, "--abi")), momi, Need(args, "--out"));
        else if (format == "relay")
            id = UpdateBundle.Pack(seed, Need(args, "--mod"), Need(args, "--relay"), Opt(args, "--relay-windowed"), long.Parse(Need(args, "--seq")),
                Need(args, "--version"), Opt(args, "--commit") ?? "", args.Contains("--dry-run"), momi, Need(args, "--out"), newNames: args.Contains("--new-names"));
        else
            throw new ArgumentException("--format is relay or native");
        output.WriteLine(id);
        return 0;
    }

    /// <summary>One GitHub check into a folder (tests, and by hand): update-fetch --dir &lt;mpDir&gt; [--from &lt;release download URL&gt;].</summary>
    static int Fetch(string[] args, TextWriter output)
    {
        var store = new UpdateStore(Need(args, "--dir"));
        var result = new GitHubUpdates(store, UpdateKeys.Public, Opt(args, "--from"), log: _ => { }).CheckAsync(CancellationToken.None).GetAwaiter().GetResult();
        output.WriteLine(result);
        return result.StartsWith("staged", StringComparison.Ordinal) || result == "up to date" ? 0 : 1;
    }

    static int Verify(string[] args, TextWriter output, TextWriter error)
    {
        var path = args.FirstOrDefault(a => !a.StartsWith('-')) ?? throw new ArgumentException("update-verify needs a bundle file");
        if (UpdateKeys.Public is null)
        {
            error.WriteLine("update-verify: this relay build has no update key (Update/update-public.key); every bundle would be refused.");
            return 1;
        }
        if (UpdateBundle.VerifyFile(path, UpdateKeys.Public, out var header) is { } problem)
        {
            error.WriteLine("update-verify: " + problem);
            return 1;
        }
        var m = header!.Manifest;
        output.WriteLine($"ok seq={m.Seq} version={m.Version} id={UpdateBundle.HashFile(path)} size={new FileInfo(path).Length} files={m.Files.Count} dryRun={m.DryRun.ToString().ToLowerInvariant()}");
        return 0;
    }
}
