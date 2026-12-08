namespace MistriaTogether.Relay.Steam;

/// <summary>The steam-* test commands print to the console and to a file: the Windows build has no console window, so the tester sends the file back.</summary>
static class SteamOutput
{
    public static TextWriter Open(TextWriter console, string fileName, out string path)
    {
        path = Path.Combine(Environment.CurrentDirectory, fileName);
        StreamWriter file;
        try
        {
            file = new StreamWriter(path) { AutoFlush = true };
        }
        catch (Exception)
        {
            path = Path.Combine(Path.GetTempPath(), fileName);
            file = new StreamWriter(path) { AutoFlush = true };
        }
        return new TeeWriter(console, file);
    }

    sealed class TeeWriter(TextWriter first, TextWriter second) : TextWriter
    {
        public override System.Text.Encoding Encoding => first.Encoding;
        public override void Write(char value)
        {
            first.Write(value);
            second.Write(value);
        }
        public override void Write(string? value)
        {
            first.Write(value);
            second.Write(value);
        }
        protected override void Dispose(bool disposing)
        {
            if (disposing)
                second.Dispose();
            base.Dispose(disposing);
        }
    }
}
