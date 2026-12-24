// Lee, sin cambiar nada, la base y el registro que escribe IPBan. Usa la SQLite que ya trae Windows (winsqlite3.dll).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;

public sealed class Bloqueo
{
    public string Direccion, Servicio, Usuario;
    public long Intentos;
    public DateTime Desde;
    public DateTime? Hasta;
}

public sealed class Suceso
{
    public DateTime Cuando;
    public string Que, Direccion, Usuario, Servicio;
    public long Intentos;     // solo en los bloqueos
}

public static class Lector
{
    const string Dll = "winsqlite3.dll";
    [DllImport(Dll)] static extern int sqlite3_open_v2(byte[] archivo, out IntPtr db, int opciones, IntPtr vfs);
    [DllImport(Dll)] static extern int sqlite3_close(IntPtr db);
    [DllImport(Dll)] static extern int sqlite3_busy_timeout(IntPtr db, int ms);
    [DllImport(Dll)] static extern int sqlite3_prepare_v2(IntPtr db, byte[] sql, int largo, out IntPtr consulta, IntPtr resto);
    [DllImport(Dll)] static extern int sqlite3_step(IntPtr consulta);
    [DllImport(Dll)] static extern int sqlite3_finalize(IntPtr consulta);
    [DllImport(Dll)] static extern int sqlite3_column_count(IntPtr consulta);
    [DllImport(Dll)] static extern IntPtr sqlite3_column_text(IntPtr consulta, int columna);
    [DllImport(Dll)] static extern int sqlite3_column_bytes(IntPtr consulta, int columna);
    [DllImport(Dll)] static extern IntPtr sqlite3_errmsg(IntPtr db);

    static byte[] Utf8(string texto) { return Encoding.UTF8.GetBytes(texto + "\0"); }

    // Un texto por columna; null si está vacía. escribir solo lo usan las pruebas, para hacer una base de mentira.
    public static List<string[]> Consultar(string archivo, string sql, bool escribir = false)
    {
        IntPtr db, consulta = IntPtr.Zero;
        var filas = new List<string[]>();
        int r = sqlite3_open_v2(Utf8(archivo), out db, escribir ? 6 : 1, IntPtr.Zero);
        try
        {
            if (r != 0) throw new IOException("No se pudo abrir la base de IPBan (" + r + ").");
            sqlite3_busy_timeout(db, 5000);
            r = sqlite3_prepare_v2(db, Utf8(sql), -1, out consulta, IntPtr.Zero);
            if (r == 0)
                while ((r = sqlite3_step(consulta)) == 100)
                {
                    var fila = new string[sqlite3_column_count(consulta)];
                    for (int c = 0; c < fila.Length; c++)
                    {
                        IntPtr p = sqlite3_column_text(consulta, c);
                        if (p == IntPtr.Zero) continue;
                        var b = new byte[sqlite3_column_bytes(consulta, c)];
                        Marshal.Copy(p, b, 0, b.Length);
                        fila[c] = Encoding.UTF8.GetString(b);
                    }
                    filas.Add(fila);
                }
            if (r != 0 && r != 101) throw new IOException("No se pudo leer la base de IPBan: " + Marshal.PtrToStringAnsi(sqlite3_errmsg(db)));
            return filas;
        }
        finally
        {
            if (consulta != IntPtr.Zero) sqlite3_finalize(consulta);
            if (db != IntPtr.Zero) sqlite3_close(db);
        }
    }

    static DateTime Fecha(string ms) { return new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddMilliseconds(long.Parse(ms, CultureInfo.InvariantCulture)).ToLocalTime(); }

    // Null es para siempre: IPBan le pone 27 años.
    static DateTime? Hasta(string ms)
    {
        if (ms == null || ms == "0") return null;
        var f = Fecha(ms);
        return f > DateTime.Now.AddYears(20) ? (DateTime?)null : f;
    }

    public static List<Bloqueo> Bloqueos(string archivo)
    {
        var lista = new List<Bloqueo>();
        if (!File.Exists(archivo)) return lista;
        // Estados de IPBan: 0 bloqueada, 1 por bloquear, 2 y 4 por soltar, 3 solo con intentos fallidos.
        foreach (var f in Consultar(archivo, "SELECT IPAddressText, Source, UserName, FailedLoginCount, BanDate, BanEndDate FROM IPAddresses " +
            "WHERE State IN (0, 1) AND BanDate > 0 ORDER BY BanDate DESC LIMIT 5000"))
            lista.Add(new Bloqueo
            {
                Direccion = f[0], Servicio = Limpiar(f[1]), Usuario = Limpiar(f[2]), Intentos = long.Parse(f[3], CultureInfo.InvariantCulture),
                Desde = Fecha(f[4]), Hasta = Hasta(f[5])
            });
        return lista;
    }

    // El nombre de usuario lo escribe el atacante: sin saltos, sin caracteres que voltean el texto y con tope.
    public static string Limpiar(string texto)
    {
        if (string.IsNullOrEmpty(texto)) return "";
        var s = new StringBuilder();
        foreach (char c in texto)
        {
            if (s.Length >= 80) { s.Append('…'); break; }
            var tipo = char.GetUnicodeCategory(c);
            bool malo = char.IsControl(c) || tipo == UnicodeCategory.Format || tipo == UnicodeCategory.LineSeparator || tipo == UnicodeCategory.ParagraphSeparator;
            s.Append(malo ? '·' : c);
        }
        return s.ToString();
    }

    static readonly TimeSpan Tope = TimeSpan.FromSeconds(1);
    static Regex Patron(string p) { return new Regex(p, RegexOptions.CultureInvariant | RegexOptions.Compiled, Tope); }
    static readonly Regex Renglon = Patron(@"^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)[.,]\d+\|[A-Z]+\|[^|]*\|(.*)$");
    static readonly KeyValuePair<string, Regex>[] Mensajes =
    {
        new KeyValuePair<string, Regex>("Intento fallido", Patron(@"^Login failure: (?<ip>[^,\s]+), (?<u>.*?), (?<s>[^,]*), \d+, ")),
        new KeyValuePair<string, Regex>("Intento fallido (no se cuenta)", Patron(@"^Login failure, ignoring whitelisted ip address (?<ip>[^,\s]+), (?<u>.*), (?<s>[^,]*), reason: ")),
        new KeyValuePair<string, Regex>("Bloqueo", Patron(@"^Banning ip address: (?<ip>[^,\s]+), user name: (?<u>.*?), config blacklisted: (?:True|False), count: (?<n>\d{1,9}),")),
        new KeyValuePair<string, Regex>("Desbloqueo", Patron(@"^Un-banning (?:whitelisted )?ip address (?<ip>[^,\s]+), ")),
        // Se venció el primer bloqueo; si insiste, el siguiente dura más.
        new KeyValuePair<string, Regex>("Desbloqueo", Patron(@"^Preparing ip address (?<ip>[^,\s]+) for next ban time ")),
        new KeyValuePair<string, Regex>("Desbloqueo pedido a mano", Patron(@"^Queueing [1-9]\d* ip addresses to unban ")),
        new KeyValuePair<string, Regex>("Entrada correcta", Patron(@"^Login succeeded, address: (?<ip>[^,\s]+), user name: (?<u>.*), source: (?<s>[^,]*)")),
    };

    public static Suceso Leer(string renglon)
    {
        try
        {
            var m = Renglon.Match(renglon);
            if (!m.Success) return null;
            DateTime cuando;
            if (!DateTime.TryParseExact(m.Groups[1].Value, "yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture, DateTimeStyles.None, out cuando)) return null;
            foreach (var par in Mensajes)
            {
                var d = par.Value.Match(m.Groups[2].Value);
                if (!d.Success) continue;
                IPAddress ip;
                if (d.Groups["ip"].Success && !IPAddress.TryParse(d.Groups["ip"].Value, out ip)) return null;
                return new Suceso { Cuando = cuando, Que = par.Key, Direccion = d.Groups["ip"].Value, Usuario = Limpiar(d.Groups["u"].Value), Servicio = Limpiar(d.Groups["s"].Value), Intentos = d.Groups["n"].Success ? long.Parse(d.Groups["n"].Value, CultureInfo.InvariantCulture) : 0 };
            }
        }
        catch (RegexMatchTimeoutException) { }
        return null;
    }

    // Lo más nuevo primero. Con tope: a lo más los últimos 4 MB del registro.
    public static List<Suceso> Registro(string carpeta, int cuantos)
    {
        var lista = new List<Suceso>();
        if (!Directory.Exists(carpeta)) return lista;
        var archivos = new DirectoryInfo(carpeta).GetFiles("logfile*.txt");
        Array.Sort(archivos, (a, b) => b.LastWriteTimeUtc.CompareTo(a.LastWriteTimeUtc));
        long queda = 4 * 1024 * 1024;
        foreach (var archivo in archivos)
        {
            if (queda <= 0 || lista.Count >= cuantos) break;
            var parte = new List<Suceso>();
            try
            {
                using (var f = new FileStream(archivo.FullName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                {
                    if (f.Length > queda) f.Seek(-queda, SeekOrigin.End);
                    queda -= Math.Min(queda, f.Length);
                    using (var r = new StreamReader(f, Encoding.UTF8))
                    {
                        string renglon;
                        while ((renglon = r.ReadLine()) != null) { var s = Leer(renglon); if (s != null) parte.Add(s); }
                    }
                }
            }
            catch (FileNotFoundException) { continue; }   // IPBan lo cambió de nombre mientras se leía
            parte.Reverse();
            lista.AddRange(parte);
        }
        if (lista.Count > cuantos) lista.RemoveRange(cuantos, lista.Count - cuantos);
        return lista;
    }
}
