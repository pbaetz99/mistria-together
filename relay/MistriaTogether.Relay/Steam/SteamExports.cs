namespace MistriaTogether.Relay.Steam;

/// <summary>
/// "mt-relay steam-exports": lists which Steam functions the relay needs are in the game's Steam library, without
/// starting Steam. Run it on each OS (the Windows steam_api64.dll may not be the same SDK as the Linux library).
/// </summary>
public static class SteamExports
{
    public static int Run(SteamOptions options, TextWriter console)
    {
        using var tee = SteamOutput.Open(console, "steam-exports.txt", out var path);
        var output = (TextWriter)tee;
        output.WriteLine($"This text is also saved as {path}");
        string library;
        try
        {
            library = SteamSetup.LibraryPath(options);
        }
        catch (Exception ex)
        {
            output.WriteLine($"FAIL  {ex.Message}");
            output.WriteLine("RESULT: FAILED. Send this text back.");
            return 1;
        }
        output.WriteLine($"Library: {library}");
        return Report(SteamFlat.Probe(library), output);
    }

    /// <summary>Prints one line per function and the result; 0 when none is missing.</summary>
    public static int Report(IReadOnlyList<(string Name, bool Present)> functions, TextWriter output)
    {
        foreach (var (name, present) in functions)
            output.WriteLine($"{(present ? "OK     " : "MISSING")}  {name}");
        var missing = functions.Count(f => !f.Present);
        output.WriteLine(missing == 0
            ? $"RESULT: OK, all {functions.Count} functions the relay needs are in the library."
            : $"RESULT: FAILED, {missing} of {functions.Count} functions are missing; Steam would stay off. Send this text back.");
        return missing == 0 ? 0 : 1;
    }
}
