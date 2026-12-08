using System.Net;
using System.Net.Sockets;
using System.Text.Json.Nodes;
using MistriaTogether.Relay.Modes;
using MistriaTogether.Relay.Status;

namespace MistriaTogether.Relay.Tests;

public sealed class RelayHostTests
{
    [Fact]
    public async Task BusyPortIsReportedAsAnErrorNotAsListening()
    {
        var dir = Directory.CreateTempSubdirectory("momi-host").FullName;
        try
        {
            using var taken = new UdpClient(new IPEndPoint(IPAddress.Any, 0));
            var port = ((IPEndPoint)taken.Client.LocalEndPoint!).Port;
            var reporter = new StatusReporter(dir);
            var host = new RelayHost(port, dir, Path.Combine(dir, "out.json"), Path.Combine(dir, "remote.json"), reporter, "abc");
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));

            Assert.Equal(1, await host.RunAsync(cts.Token));

            await reporter.WriteOnceAsync(CancellationToken.None);
            var status = JsonNode.Parse(await File.ReadAllTextAsync(Path.Combine(dir, "mp_status.json")))!.AsObject();
            Assert.Equal("error", status["state"]!.GetValue<string>());
            Assert.Equal("host", status["role"]!.GetValue<string>());
            Assert.Equal("port_busy", status["detail"]!.GetValue<string>());
        }
        finally { Directory.Delete(dir, true); }
    }
}
