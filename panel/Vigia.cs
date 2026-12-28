// Lo que decide el icono junto al reloj: qué avisar y cuándo. Solo lee; lo único que escribe es cuándo avisó de una versión nueva.
using System;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

public sealed class Vigia
{
    readonly string carpeta;
    string firma;
    DateTime? avisado;
    public int Nuevos;

    public Vigia(string carpeta) { this.carpeta = carpeta; }

    public static DateTime Fecha(string texto)
    {
        DateTime f;
        return DateTime.TryParseExact((texto ?? "").Trim(), "yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture, DateTimeStyles.None, out f) ? f : DateTime.MinValue;
    }

    public static bool EsAviso(Suceso s) { return s.Que == "Bloqueo" || s.Que.StartsWith("Desbloqueo"); }

    // Avisa de una versión nueva una vez por semana, entre todos los que administran el equipo. «Ahora no» en el panel cuenta como aviso.
    public string RevisarVersion(Version instalada, DateTime ahora)
    {
        string ficha = Path.Combine(carpeta, "actualizacion.json"), marca = Path.Combine(carpeta, "aviso-version.txt");
        if (!File.Exists(ficha) || File.Exists(Path.Combine(carpeta, "sin-avisar.txt"))) return null;
        var hay = Regex.Match(File.ReadAllText(ficha), "\"Disponible\":\\s*\"(\\d{1,4}\\.\\d{1,4}\\.\\d{1,4})\"");
        if (!hay.Success || new Version(hay.Groups[1].Value) <= instalada) return null;
        string cual = hay.Groups[1].Value;
        var antes = File.Exists(marca) ? File.ReadAllText(marca).Trim().Split('|') : new string[0];
        if (antes.Length == 3 && antes[0] == cual && Math.Abs((ahora - Fecha(antes[1])).TotalDays) < 7) return null;
        File.WriteAllText(marca, cual + "|" + ahora.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture) + "|avisado");
        return "Hay una actualización disponible: " + cual + ". Da clic para ver las mejoras.";
    }

    // El texto para avisar, o null si no hay nada que decir.
    public string Revisar()
    {
        string motor = Path.Combine(carpeta, "motor"), marca = Path.Combine(carpeta, "avisos-vistos.txt");
        // Si nada cambió no se vuelve a leer.
        string ahora = string.Join("|", new[] { Path.Combine(motor, "logfile.txt"), marca }.Select(a => { var i = new FileInfo(a); return i.Exists ? i.Length + "-" + i.LastWriteTimeUtc.Ticks : ""; }));
        if (ahora == firma) return null;
        var visto = File.Exists(marca) ? Fecha(File.ReadAllText(marca)) : DateTime.MinValue;
        var lista = Lector.Registro(motor, 20000).Where(EsAviso).ToList();
        firma = ahora;
        Nuevos = lista.Count(s => s.Cuando > visto);
        bool primera = avisado == null;
        var desde = avisado ?? visto;
        var bloqueos = lista.Where(s => s.Que == "Bloqueo" && s.Cuando > desde).ToList();
        avisado = lista.Count == 0 ? desde : new[] { desde, lista.Max(s => s.Cuando) }.Max();
        if (bloqueos.Count == 0) return null;
        if (primera) return bloqueos.Count == 1 ? "Hay 1 bloqueo que no has visto." : "Hay " + bloqueos.Count + " bloqueos que no has visto.";
        return bloqueos.Count == 1 ? "Se bloqueó " + bloqueos[0].Direccion + "." : "Se bloquearon " + bloqueos.Count + " direcciones.";
    }
}
