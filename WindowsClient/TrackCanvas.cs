using System.ComponentModel;
using System.Drawing.Drawing2D;

namespace FormulaHotlap;

internal sealed class TrackCanvas : Control
{
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    internal Circuit? Circuit { get; set; }
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    internal Frame? Race { get; set; }
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    internal Lap? Ghost { get; set; }
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    internal double? ReplayTime { get; set; }
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    internal TrainingCar[]? Training { get; set; }
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    internal bool Follow { get; set; } = true;

    internal TrackCanvas()
    {
        DoubleBuffered = true;
        Dock = DockStyle.Fill;
        BackColor = Color.FromArgb(12, 26, 38);
        ResizeRedraw = true;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        if (Circuit is not { } circuit) return;
        var g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        var centre = new Coordinate(426, 377);
        double zoom = Math.Min(Width / 850.0, Height / 575.0);
        if (Follow && Race is { } race)
        {
            centre = new Coordinate(race.Position.X + 24 * Math.Cos(race.Heading) + race.Velocity.X * .21,
                                    race.Position.Y + 24 * Math.Sin(race.Heading) + race.Velocity.Y * .21);
            zoom *= 2.72 / 1.19;
        }
        PointF Map(double x, double y) => new((float)(Width / 2.0 + (x - centre.X) * zoom),
                                             (float)(Height / 2.0 - (y - centre.Y) * zoom));
        var track = circuit.Points.Select(point => Map(point.X, point.Y)).ToArray();
        using var edge = new Pen(Color.FromArgb(66, 111, 125), (float)((circuit.Width + 5) * zoom)) { LineJoin = LineJoin.Round };
        using var road = new Pen(Color.FromArgb(37, 68, 91), (float)(circuit.Width * zoom)) { LineJoin = LineJoin.Round };
        g.DrawPolygon(edge, track);
        g.DrawPolygon(road, track);
        var (sx, sy) = circuit.Start;
        var (nx, ny) = circuit.Side;
        using var start = new Pen(Color.FromArgb(192, 214, 215), 2);
        g.DrawLine(start, Map(sx - nx * circuit.Width / 2, sy - ny * circuit.Width / 2),
                          Map(sx + nx * circuit.Width / 2, sy + ny * circuit.Width / 2));

        void Car(double x, double y, double heading, Color color)
        {
            var point = Map(x, y);
            var saved = g.Save();
            g.TranslateTransform(point.X, point.Y);
            g.RotateTransform((float)(-heading * 180 / Math.PI));
            float s = (float)zoom;
            using var body = new SolidBrush(color);
            g.FillRectangle(Brushes.Black, -8*s, -8*s, 6*s, 16*s);
            g.FillRectangle(Brushes.Black, 4*s, -7*s, 5*s, 14*s);
            g.FillRectangle(body, -10*s, -6*s, 3*s, 12*s);
            PointF[] silhouette = [new(-7*s,-5*s),new(2*s,-4*s),new(10*s,-2*s),new(10*s,2*s),new(2*s,4*s),new(-7*s,5*s)];
            g.FillPolygon(body, silhouette);
            g.FillRectangle(body, 8*s, -6*s, 3*s, 12*s);
            g.FillEllipse(Brushes.Black, -5*s, -2*s, 7*s, 4*s);
            g.Restore(saved);
        }

        if (Training is { } field)
        {
            Color[] colors = [Color.Turquoise, Color.Coral, Color.Khaki, Color.LightGreen, Color.MediumPurple];
            foreach (var car in field)
                Car(car.X, car.Y, car.Heading, car.Done ? Color.SlateGray : colors[car.Id % colors.Length]);
        }

        if (Ghost is { } ghost && (ReplayTime ?? Race?.Elapsed) is { } clock && clock <= ghost.Time)
        {
            var samples = ghost.Replay;
            int next = Array.FindIndex(samples, item => item.Time >= clock);
            if (next < 0) next = samples.Length - 1;
            var a = samples[Math.Max(0, next - 1)];
            var b = samples[next];
            double fraction = b.Time == a.Time ? 0 : Math.Clamp((clock - a.Time) / (b.Time - a.Time), 0, 1);
            Car(a.X + (b.X - a.X) * fraction, a.Y + (b.Y - a.Y) * fraction,
                a.Heading + Math.IEEERemainder(b.Heading - a.Heading, 2 * Math.PI) * fraction, Color.Gold);
        }
        if (Race is { } player) Car(player.Position.X, player.Position.Y, player.Heading, Color.Turquoise);
    }
}
