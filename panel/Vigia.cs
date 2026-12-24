// Lo que decide el icono junto al reloj: qué avisar y cuándo. Solo lee; no cambia nada.
using System;
using System.Globalization;
using System.IO;
using System.Linq;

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
