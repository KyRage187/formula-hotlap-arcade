using System.Diagnostics;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;

namespace FormulaHotlap;

internal sealed record Coordinate(double X, double Y);
internal sealed record Circuit(Coordinate[] Points, double Width, Coordinate Start, Coordinate Side);
internal sealed record Sample(double Time, double X, double Y, double Heading);
internal sealed record Lap(double Time, double[] Splits, Sample[] Replay);
internal sealed record Frame(Coordinate Position, Coordinate Velocity, double Heading, double Speed,
    double Clock, double? Elapsed, Lap? LastLap);
internal sealed record Driver(Guid Id, string Name, double Time);
internal sealed record DriverReplay(Guid Id, string Name, Lap Record);
internal sealed record VerifiedLap(int Generation, int CandidateID, Lap Record, int[] ActionCodes);
internal sealed record TrainingCar(int Id, double X, double Y, double Heading, bool Done);
internal sealed record TrainingMessage(string Type, int Generation, double Elapsed, TrainingCar[]? Drivers,
    int Finished, JsonElement Fastest);

internal sealed class GameProcess : IDisposable
{
    internal static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    private readonly Process process;
    private readonly Task<string> stderr;

    internal GameProcess(params string[] arguments)
    {
        var start = new ProcessStartInfo(Path.Combine(AppContext.BaseDirectory, "core", "GameCore.exe"))
        {
            CreateNoWindow = true,
            UseShellExecute = false,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardInputEncoding = new UTF8Encoding(false),
            StandardOutputEncoding = Encoding.UTF8
        };
        foreach (var argument in arguments) start.ArgumentList.Add(argument);
        process = Process.Start(start) ?? throw new IOException("Spielkern konnte nicht gestartet werden.");
        stderr = process.StandardError.ReadToEndAsync();
    }

    internal Task Send(string line) => process.StandardInput.WriteLineAsync(line);
    internal Task Send<T>(T payload) => Send(JsonSerializer.Serialize(payload, Json));

    internal async Task<T> Read<T>(CancellationToken cancellation = default)
    {
        string? line = await process.StandardOutput.ReadLineAsync(cancellation);
        if (line is null)
        {
            string detail = await stderr.WaitAsync(cancellation);
            throw new IOException(string.IsNullOrWhiteSpace(detail) ? "Spielkern wurde beendet." : detail.Trim());
        }
        return JsonSerializer.Deserialize<T>(line, Json) ?? throw new IOException("Ungültige Antwort des Spielkerns.");
    }

    public void Dispose()
    {
        if (!process.HasExited) process.Kill();
        process.Dispose();
    }
}

internal sealed class DriverCatalog : IDisposable
{
    private readonly HttpClient http = new(new HttpClientHandler { AllowAutoRedirect = false })
    {
        BaseAddress = new Uri("https://hp-home.taila1baaa.ts.net/v1/"),
        Timeout = TimeSpan.FromSeconds(12)
    };

    internal async Task<Driver[]> List() =>
        await http.GetFromJsonAsync<Driver[]>("drivers") ?? throw new IOException("Die Fahrerliste fehlt.");

    internal async Task<DriverReplay> Download(Driver driver)
    {
        var data = await http.GetFromJsonAsync<DriverReplay>($"drivers/{driver.Id}")
            ?? throw new IOException("Das Replay fehlt.");
        if (data.Id != driver.Id || data.Name != driver.Name || data.Record.Time != driver.Time
            || data.Record.Splits.Length != 5 || data.Record.Replay.Length < 2)
            throw new IOException("Der Server hat ein ungültiges Replay geliefert.");
        return data;
    }

    internal async Task Publish(string name, JsonElement lap)
    {
        using var response = await http.PostAsJsonAsync("drivers",
            new { name, physics = "kieselring-arcade-250-50-v1", lap });
        if ((int)response.StatusCode == 422) throw new IOException("Der Server konnte die Runde nicht reproduzieren.");
        response.EnsureSuccessStatusCode();
    }

    public void Dispose() => http.Dispose();
}
