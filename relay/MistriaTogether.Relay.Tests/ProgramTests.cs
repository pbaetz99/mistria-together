namespace MistriaTogether.Relay.Tests;

public sealed class ProgramTests
{
    /// <summary>A mistyped --port crashed the relay at startup; the game then only saw "helper isn't running".</summary>
    [Theory]
    [InlineData("abc")]
    [InlineData("0")]
    [InlineData("70000")]
    public async Task ABadPortValueIsAnErrorNotACrash(string value)
    {
        Assert.Equal(1, await Program.Main(["host", "--port", value]));
    }
}
