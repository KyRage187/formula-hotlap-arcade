using System.Diagnostics;
using System.Globalization;
using System.Text.Json;

namespace FormulaHotlap;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        ApplicationConfiguration.Initialize();
        Application.Run(new HotlapWindow());
    }
}

internal sealed class HotlapWindow : Form
{
    private enum Screen { Menu, Race, Catalog, Replay, Training }

    private readonly TrackCanvas canvas = new();
    private readonly DriverCatalog catalog = new();
    private readonly System.Windows.Forms.Timer timer = new() { Interval = 12 };
    private readonly Stopwatch clock = new();
    private readonly HashSet<Keys> keys = [];
    private readonly FlowLayoutPanel toolbar = new() { Dock = DockStyle.Top, Height = 53, Padding = new Padding(10, 9, 0, 0) };
    private readonly ListBox drivers = new() { Dock = DockStyle.Fill, DisplayMember = nameof(DriverRow.Title) };
    private readonly Label status = new() { Dock = DockStyle.Bottom, Height = 41, Padding = new Padding(12, 10, 12, 0) };
    private readonly TextBox driverName = new() { Width = 165, MaxLength = 40, PlaceholderText = "Name des Fahrers" };
    private readonly NumericUpDown population = new() { Minimum = 4, Maximum = 64, Value = 20, Width = 61 };
    private readonly NumericUpDown mutation = new() { Minimum = 0.001M, Maximum = 1, Value = 0.065M, Increment = 0.005M, DecimalPlaces = 3, Width = 77 };
    private readonly string savePath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "Formula Hotlap", "Windows");
    private readonly CancellationTokenSource lifetime = new();
    private GameProcess? raceProcess;
    private GameProcess? trainingProcess;
    private Screen screen;
    private JsonElement fastest;
    private double bestTraining = double.PositiveInfinity;
    private Lap? personalBest;
    private Lap? selectedGhost;
    private double lastTick;
    private double tickDebt;
    private bool updating;
    private bool reset;
    private bool paused;
    private bool busy;

    private sealed record DriverRow(Driver Driver)
    {
        public string Title => $"{Driver.Name}   ·   {Time(Driver.Time)}";
    }

    internal HotlapWindow()
    {
        Text = "Formula Hotlap Arcade · Windows Testbuild";
        Font = new Font("Segoe UI", 11);
        ForeColor = Color.WhiteSmoke;
        BackColor = Color.FromArgb(18, 38, 53);
        ClientSize = new Size(1080, 700);
        MinimumSize = new Size(760, 520);
        KeyPreview = true;
        drivers.BackColor = Color.FromArgb(18, 38, 53);
        drivers.ForeColor = ForeColor;
        Controls.Add(canvas);
        Controls.Add(drivers);
        Controls.Add(status);
        Controls.Add(toolbar);
        timer.Tick += async (_, _) => await DrawNextFrame();
        Deactivate += (_, _) =>
        {
            keys.Clear();
            if (screen == Screen.Race) paused = true;
        };
        Shown += async (_, _) =>
        {
            try
            {
                LoadSaves();
                raceProcess = new GameProcess();
                using var timeout = CancellationTokenSource.CreateLinkedTokenSource(lifetime.Token);
                timeout.CancelAfter(TimeSpan.FromSeconds(8));
                canvas.Circuit = await raceProcess.Read<Circuit>(timeout.Token);
                canvas.Invalidate();
            }
            catch (Exception error) { ShowError(error); }
        };
        Show(Screen.Menu);
    }

    private void Show(Screen view)
    {
        screen = view;
        toolbar.Controls.Clear();
        drivers.Visible = view == Screen.Catalog;
        canvas.Visible = view != Screen.Catalog;
        canvas.Race = null;
        canvas.Training = null;
        canvas.ReplayTime = null;
        canvas.Follow = false;
        keys.Clear();
        paused = false;
        status.Text = "";

        if (view == Screen.Menu)
        {
            Add("Fahren", () => StartRace(personalBest));
            Add("Trainieren", () => Show(Screen.Training));
            Add("Geteilte Fahrer", () => Show(Screen.Catalog));
            status.Text = $"Kieselring   ·   Bestzeit {Time(personalBest?.Time)}";
        }
        else
        {
            Add("Zurück", () =>
            {
                if (trainingProcess is not null) { status.Text = "Beende den Lauf, um zurückzugehen."; return; }
                Show(Screen.Menu);
            });
        }

        switch (view)
        {
            case Screen.Catalog:
                drivers.Items.Clear();
                Add("Aktualisieren", async () => await Online(async () =>
                {
                    var rows = await catalog.List();
                    drivers.Items.Clear();
                    drivers.Items.AddRange(rows.Select(row => new DriverRow(row)).ToArray());
                    status.Text = rows.Length == 0 ? "Noch keine Fahrer freigegeben." : $"{rows.Length} geteilte Fahrer";
                }));
                Add("Replay ansehen", async () => await UseDriver(true));
                Add("Als Ghost fahren", async () => await UseDriver(false));
                status.Text = "Klicke auf Aktualisieren, um geteilte Fahrer zu laden.";
                break;
            case Screen.Race:
                Add("Pause", () => paused = !paused);
                Add("Neu starten", () => reset = true);
                Add("Kamera wechseln", () => canvas.Follow = !canvas.Follow);
                canvas.Follow = true;
                canvas.Ghost = selectedGhost;
                reset = true;
                break;
            case Screen.Replay:
                Add("Wiederholen", () => clock.Restart());
                canvas.Ghost = selectedGhost;
                break;
            case Screen.Training:
                LabelSetting("Fahrer", population);
                LabelSetting("Mutation", mutation);
                Add("Training starten", async () => await RunTraining());
                Add("Pause", async () => await ControlTraining(false));
                Add("Beenden", async () => await ControlTraining(true));
                toolbar.Controls.Add(driverName);
                Add("Freigeben", async () => await Publish());
                status.Text = fastest.ValueKind == JsonValueKind.Object
                    ? $"Gespeicherter Fahrer · {Time(bestTraining)}" : "Swift · Evolutionsstrategie";
                break;
        }
        clock.Restart();
        lastTick = 0;
        tickDebt = 0;
        timer.Enabled = view is Screen.Race or Screen.Replay;
        canvas.Invalidate();
    }

    private void Add(string label, Action action)
    {
        var button = new Button { Text = label, AutoSize = true, Height = 32, Padding = new Padding(7, 0, 7, 0),
            ForeColor = Color.WhiteSmoke, FlatStyle = FlatStyle.Flat, BackColor = Color.FromArgb(28, 62, 76) };
        button.FlatAppearance.BorderSize = 0;
        button.Click += (_, _) => action();
        toolbar.Controls.Add(button);
    }

    private void LabelSetting(string label, Control input)
    {
        toolbar.Controls.Add(new Label { Text = label, AutoSize = true, Padding = new Padding(2, 6, 0, 0) });
        toolbar.Controls.Add(input);
    }

    private void StartRace(Lap? ghost)
    {
        if (canvas.Circuit is null || raceProcess is null)
        {
            status.Text = "Kieselring ist noch nicht geladen.";
            return;
        }
        selectedGhost = ghost;
        Show(Screen.Race);
    }

    private async Task DrawNextFrame()
    {
        if (updating) return;
        if (screen == Screen.Replay)
        {
            canvas.ReplayTime = clock.Elapsed.TotalSeconds;
            if (selectedGhost is { } replay && canvas.ReplayTime > replay.Time) canvas.ReplayTime = replay.Time;
            canvas.Invalidate();
            return;
        }
        if (screen != Screen.Race || raceProcess is null) return;
        double now = clock.Elapsed.TotalSeconds;
        double delta = Math.Clamp(now - lastTick, 0, .125);
        lastTick = now;
        if (paused && !reset) { status.Text = "Pause   ·   Esc zum Fortsetzen"; return; }
        tickDebt += delta * 120;
        int ticks = Math.Min(16, (int)tickDebt);
        if (ticks == 0 && !reset) return;
        tickDebt -= ticks;
        bool restart = reset;
        reset = false;
        updating = true;
        try
        {
            int steer = (keys.Contains(Keys.A) || keys.Contains(Keys.Left) ? 1 : 0)
                - (keys.Contains(Keys.D) || keys.Contains(Keys.Right) ? 1 : 0);
            int code = steer + 1 + (keys.Contains(Keys.S) || keys.Contains(Keys.Down) ? 3 : 0);
            await raceProcess.Send(new { ticks, code, reset = restart });
            using var timeout = CancellationTokenSource.CreateLinkedTokenSource(lifetime.Token);
            timeout.CancelAfter(TimeSpan.FromSeconds(3));
            Frame frame = await raceProcess.Read<Frame>(timeout.Token);
            if (screen != Screen.Race) return;
            canvas.Race = frame;
            if (frame.LastLap is { } lap && lap.Time < (personalBest?.Time ?? double.PositiveInfinity))
            {
                personalBest = lap;
                Save("best-lap.json", JsonSerializer.Serialize(lap, GameProcess.Json));
            }
            string current = frame.Elapsed is null ? "Outlap" : Time(frame.Elapsed);
            status.Text = $"{current}   ·   {frame.Speed:F0}   ·   Bestzeit {Time(personalBest?.Time)}          A/D Lenken · S Bremse · C Kamera · R Neustart";
            if (frame.LastLap is { } completed) status.Text = $"Runde {Time(completed.Time)}   ·   {status.Text}";
            canvas.Invalidate();
        }
        catch (Exception error)
        {
            timer.Stop();
            ShowError(error);
        }
        finally { updating = false; }
    }

    private async Task Online(Func<Task> action)
    {
        if (busy) return;
        busy = true;
        Screen before = screen;
        toolbar.Enabled = false;
        try { await action(); }
        catch (Exception error) { if (screen == before) ShowError(error); }
        finally { toolbar.Enabled = true; busy = false; }
    }

    private async Task UseDriver(bool replay)
    {
        if (drivers.SelectedItem is not DriverRow row)
        {
            status.Text = "Wähle einen Fahrer aus.";
            return;
        }
        await Online(async () =>
        {
            var driver = await catalog.Download(row.Driver);
            if (replay) { selectedGhost = driver.Record; Show(Screen.Replay); }
            else StartRace(driver.Record);
        });
    }

    private async Task RunTraining()
    {
        if (trainingProcess is not null || canvas.Circuit is null) return;
        using var process = StartTrainingProcess();
        if (process is null) return;
        trainingProcess = process;
        paused = false;
        status.Text = "Training läuft …";
        try
        {
            while (!lifetime.IsCancellationRequested)
            {
                var update = await process.Read<TrainingMessage>(lifetime.Token);
                if (update.Type == "frame")
                {
                    canvas.Training = update.Drivers;
                    status.Text = $"Generation {update.Generation}   ·   {Time(update.Elapsed)}   ·   Beste bestätigte Runde {Time(bestTraining)}";
                    canvas.Invalidate();
                }
                else if (update.Type == "generation" && update.Fastest.ValueKind == JsonValueKind.Object)
                {
                    var result = update.Fastest.Deserialize<VerifiedLap>(GameProcess.Json)
                        ?? throw new IOException("Die bestätigte Runde fehlt.");
                    if (result.Record.Time < bestTraining)
                    {
                        bestTraining = result.Record.Time;
                        fastest = update.Fastest;
                        Save("trained-lap.json", fastest.GetRawText());
                    }
                }
            }
        }
        catch (Exception error) { if (trainingProcess == process) ShowError(error); }
        finally { if (trainingProcess == process) trainingProcess = null; }
    }

    private GameProcess? StartTrainingProcess()
    {
        try
        {
            return new GameProcess("train", population.Value.ToString(CultureInfo.InvariantCulture),
                                  mutation.Value.ToString(CultureInfo.InvariantCulture));
        }
        catch (Exception error) { ShowError(error); return null; }
    }

    private async Task ControlTraining(bool stop)
    {
        if (trainingProcess is not { } process) return;
        try
        {
            if (stop)
            {
                trainingProcess = null;
                await process.Send("stop");
                status.Text = $"Training beendet   ·   Beste bestätigte Runde {Time(bestTraining)}";
            }
            else
            {
                paused = !paused;
                await process.Send(paused ? "pause" : "resume");
                status.Text = paused ? "Training pausiert." : "Training läuft …";
            }
        }
        catch (Exception error) { ShowError(error); }
    }

    private async Task Publish()
    {
        if (fastest.ValueKind != JsonValueKind.Object) { status.Text = "Es gibt noch keine bestätigte Trainingsrunde."; return; }
        string name = driverName.Text.Trim();
        if (name.Length == 0) { status.Text = "Gib dem Fahrer einen Namen."; return; }
        JsonElement lap = fastest;
        await Online(async () =>
        {
            await catalog.Publish(name, lap);
            status.Text = $"{name} ist freigegeben.";
        });
    }

    private void LoadSaves()
    {
        string best = Path.Combine(savePath, "best-lap.json");
        if (File.Exists(best)) personalBest = JsonSerializer.Deserialize<Lap>(File.ReadAllText(best), GameProcess.Json);
        string training = Path.Combine(savePath, "trained-lap.json");
        if (!File.Exists(training)) return;
        using var document = JsonDocument.Parse(File.ReadAllText(training));
        var lap = document.RootElement.Deserialize<VerifiedLap>(GameProcess.Json);
        if (lap is null) return;
        fastest = document.RootElement.Clone();
        bestTraining = lap.Record.Time;
    }

    private void Save(string file, string text)
    {
        Directory.CreateDirectory(savePath);
        string target = Path.Combine(savePath, file);
        File.WriteAllText(target + ".tmp", text);
        File.Move(target + ".tmp", target, true);
    }

    private void ShowError(Exception error)
    {
        if (!lifetime.IsCancellationRequested) status.Text = error.Message;
    }

    private static string Time(double? value) => value is double seconds && double.IsFinite(seconds)
        ? seconds.ToString("F3", CultureInfo.GetCultureInfo("de-DE")) + " s" : "–,––– s";

    protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
    {
        if (screen == Screen.Race && keyData is Keys.Left or Keys.Right or Keys.Down)
        {
            keys.Add(keyData);
            return true;
        }
        return base.ProcessCmdKey(ref msg, keyData);
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (screen != Screen.Race || !keys.Add(e.KeyCode)) return;
        if (e.KeyCode == Keys.C) canvas.Follow = !canvas.Follow;
        if (e.KeyCode == Keys.R) reset = true;
        if (e.KeyCode == Keys.Escape) paused = !paused;
    }

    protected override void OnKeyUp(KeyEventArgs e)
    {
        keys.Remove(e.KeyCode);
        base.OnKeyUp(e);
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        lifetime.Cancel();
        timer.Dispose();
        raceProcess?.Dispose();
        catalog.Dispose();
        base.OnFormClosed(e);
    }
}
