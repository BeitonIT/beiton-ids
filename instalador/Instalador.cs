// Ventana de Beiton IDS. Un solo código para dos programas: el que instala y, con QUITAR, el que desinstala.
// No decide nada: saca los scripts de paquete\ que lleva dentro, los corre y muestra lo que contestan.
// Con PRUEBA se compila para las pruebas: no pide permisos, usa una carpeta temporal y se maneja solo.
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;

static class Programa
{
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool MoveFileEx(string origen, string destino, int opciones);

    [STAThread]
    static int Main(string[] args)
    {
#if QUITAR && !PRUEBA
        // Está dentro de la carpeta que se va a borrar: sigue desde una copia y Windows la borra al reiniciar.
        if (args.Length == 0)
        {
            string carpeta = Paquete.NuevaCarpeta("quitar");
            string copia = Path.Combine(carpeta, "Quitar.exe");
            File.Copy(Assembly.GetExecutingAssembly().Location, copia);
            MoveFileEx(copia, null, 4);
            MoveFileEx(carpeta, null, 4);
            var inicio = new ProcessStartInfo(copia, "/seguir " + Process.GetCurrentProcess().Id);
            inicio.UseShellExecute = false;
            inicio.WorkingDirectory = carpeta;
            Process.Start(inicio);
            return 0;
        }
        int anterior;
        if (args.Length == 2 && int.TryParse(args[1], out anterior))
        {
            try { using (var p = Process.GetProcessById(anterior)) p.WaitForExit(15000); } catch (ArgumentException) { }
        }
#endif
#if !QUITAR
        // Sin ventana: así lo corre la actualización automática. Solo actualiza; no instala donde no estaba.
        if (args.Length > 0 && args[0] == "/callado")
            using (var paquete = new Paquete())
            {
                Resultado r;
                try { r = paquete.Correr("instalar.ps1", "-SoloActualizar", 10); }
                catch (Exception e) { r = new Resultado { Codigo = -1, Texto = "No se pudo continuar: " + e.Message }; }
                using (var salida = Console.OpenStandardOutput())
                {
                    byte[] texto = Encoding.UTF8.GetBytes(r.Texto);
                    salida.Write(texto, 0, texto.Length);
                }
                return r.Codigo;
            }
#endif
        var app = Diseno.Iniciar();
        using (var paquete = new Paquete())
        {
            var ventana = new Ventana(paquete, args);
            app.Run(ventana);
            return ventana.Bien ? 0 : 1;
        }
    }
}

sealed class Resultado
{
    public int Codigo;
    public string Texto;
}

// Los scripts salen a una carpeta donde solo escriben los administradores: nadie los puede cambiar antes de que corran.
sealed class Paquete : IDisposable
{
    string carpeta;

    public static string NuevaCarpeta(string para)
    {
#if PRUEBA
        string donde = Path.GetTempPath();
#else
        string donde = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
#endif
        string ruta = Path.Combine(donde, "BeitonIDS-" + para + "-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(ruta);
        return ruta;
    }

    public string Ruta(string archivo) { return Path.Combine(carpeta, archivo); }

    public void Sacar()
    {
        if (carpeta != null) return;
        string nueva = NuevaCarpeta("temporal");
        carpeta = nueva;
        using (var recurso = Assembly.GetExecutingAssembly().GetManifestResourceStream("paquete.zip"))
        using (var zip = new ZipArchive(recurso, ZipArchiveMode.Read))
            zip.ExtractToDirectory(nueva);
    }

    public Resultado Correr(string script, string argumentos, int minutos)
    {
        Sacar();
        string powershell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        string orden = "[Console]::OutputEncoding = New-Object Text.UTF8Encoding $false; & '" + Ruta(script).Replace("'", "''") + "' " + argumentos + "; exit $LASTEXITCODE";
        var inicio = new ProcessStartInfo(powershell,
            "-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand " + Convert.ToBase64String(Encoding.Unicode.GetBytes(orden)));
        inicio.UseShellExecute = false;
        inicio.CreateNoWindow = true;
        inicio.RedirectStandardOutput = true;
        inicio.RedirectStandardError = true;
        inicio.StandardOutputEncoding = Encoding.UTF8;
        inicio.WorkingDirectory = Environment.SystemDirectory;
        using (var p = Process.Start(inicio))
        {
            var salida = p.StandardOutput.ReadToEndAsync();
            var errores = p.StandardError.ReadToEndAsync();
            if (!p.WaitForExit(minutos * 60000))
            {
                try { p.Kill(); } catch (InvalidOperationException) { }
                return new Resultado { Codigo = -1, Texto = "No terminó en " + minutos + " minutos y se detuvo. Puede haber quedado a medias: quita Beiton IDS desde las Aplicaciones de Windows." };
            }
            Task.WaitAll(new Task[] { salida, errores }, 10000);
            string texto = salida.IsCompleted ? salida.Result.Trim() : "";
            // PowerShell manda por errores un XML con el avance; solo interesa si el script no pudo ni empezar.
            if (texto.Length == 0 && p.ExitCode != 0)
                texto = "PowerShell no pudo correr el script. Puede estar prohibido por una directiva de este equipo.";
            return new Resultado { Codigo = p.ExitCode, Texto = texto };
        }
    }

    public void Dispose()
    {
        if (carpeta == null) return;
        try { Directory.Delete(carpeta, true); } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }
}

sealed class Ventana : Window
{
    readonly Paquete paquete;
    readonly FrameworkElement raiz;
    readonly TextBox redes, direccion;
    readonly CheckBox entrada;
    readonly TextBlock mensaje, explica;
    readonly Button hacer, cerrar;
    bool trabajando, terminado;
#if !QUITAR
    bool yaInstalado, pideDireccion;
#endif
    public bool Bien;

    T El<T>(string nombre) where T : class { return (T)raiz.FindName(nombre); }

    public Ventana(Paquete paquete, string[] args)
    {
        this.paquete = paquete;
        raiz = Diseno.Cargar(this, "Ventana.xaml");
        SizeToContent = SizeToContent.WidthAndHeight;
        ResizeMode = ResizeMode.CanMinimize;
        redes = El<TextBox>("redes"); direccion = El<TextBox>("direccion"); entrada = El<CheckBox>("entrada");
        mensaje = El<TextBlock>("mensaje"); explica = El<TextBlock>("explica");
        hacer = El<Button>("hacer"); cerrar = El<Button>("cerrar");
#if QUITAR
        Title = "Quitar Beiton IDS";
        explica.Text = "Se quitan el servicio, sus bloqueos en el firewall y su carpeta con los registros. La auditoría de Windows regresa a como estaba. " +
            "Las reglas del firewall que no son de Beiton IDS no se tocan.";
        hacer.Content = "Quitar";
#else
        Title = "Instalar Beiton IDS";
        explica.Text = "Vigila los intentos fallidos de entrar a este equipo. Al instalar solo observa: todavía no bloquea a nadie.";
        hacer.Content = "Instalar";
#endif
        El<TextBlock>("titulo").Text = Title;
        entrada.Checked += delegate { Actualizar(); };
        entrada.Unchecked += delegate { Actualizar(); };
        cerrar.Click += delegate { Close(); };
        hacer.Click += async delegate { if (Bien) AbrirPanel(); else await Hacer(); };
        // Cerrar a media instalación la dejaría incompleta.
        Closing += delegate(object s, System.ComponentModel.CancelEventArgs e) { if (trabajando) e.Cancel = true; };
#if PRUEBA
        if (args.Length > 0) Diseno.Esconder(this);
#endif
        Loaded += async delegate
        {
            await Preparar();
#if PRUEBA
            await Automatico(args);
#endif
        };
        Actualizar();
    }

    void Actualizar()
    {
        bool libre = !trabajando && !terminado;
        El<StackPanel>("opciones").IsEnabled = libre;
#if QUITAR
        hacer.IsEnabled = libre;
#else
        hacer.IsEnabled = Bien || (libre && (entrada.IsChecked == true || yaInstalado));
#endif
        cerrar.IsEnabled = !trabajando;
        El<ProgressBar>("avance").Visibility = trabajando ? Visibility.Visible : Visibility.Hidden;
    }

    void Decir(string texto, string color)
    {
        El<Border>("caja").Ver(true);
        El<Border>("caja").Background = color == "Suave" ? Diseno.Color("Encima") : Diseno.Color(color + "Suave");
        El<TextBlock>("icono").Text = color == "Verde" ? "\uE73E" : color == "Suave" ? "\uE895" : "\uE7BA";
        El<TextBlock>("icono").Foreground = mensaje.Foreground = Diseno.Color(color);
        mensaje.Text = texto;
    }

    async Task<Resultado> Correr(string script, string argumentos, int minutos)
    {
        trabajando = true;
        Actualizar();
        try { return await Task.Run(() => paquete.Correr(script, argumentos, minutos)); }
        catch (Exception e) { return new Resultado { Codigo = -1, Texto = "No se pudo continuar: " + e.Message }; }
        finally { trabajando = false; Actualizar(); }
    }

    async Task Preparar()
    {
#if QUITAR
        await Task.FromResult(0);
#else
        var r = await Correr("proponer-redes.ps1", "", 2);
        if (r.Codigo == 4)
        {
            yaInstalado = true;
            explica.Text = "Beiton IDS ya está en este equipo. Se ponen los programas nuevos; los bloqueos, los ajustes y las redes seguras se quedan como están.";
            El<TextBlock>("titulo").Text = "Actualizar Beiton IDS";
            hacer.Content = "Actualizar";
            Actualizar();
            return;
        }
        El<StackPanel>("opciones").Ver(true);
        // 0 = lista propuesta; 3 = igual, pero falta saber desde dónde está conectada la persona.
        if (r.Codigo == 0 || r.Codigo == 3) redes.Text = r.Texto.Replace("\r\n", "\n").Replace("\n", "\r\n") + "\r\n";
        else Decir("No se pudo leer la red de este equipo; escríbela tú. " + r.Texto, "Rojo");
        pideDireccion = r.Codigo == 3;
        El<StackPanel>("pideDireccion").Ver(pideDireccion);
        redes.CaretIndex = redes.Text.Length;
#endif
    }

    async Task Hacer()
    {
#if QUITAR
        Decir("Quitando…", "Suave");
        var r = await Correr("desinstalar.ps1", "", 10);
        string bien = "Listo. Beiton IDS ya no está en este equipo.";
#else
        string argumentos = "-TengoOtraEntrada -Redes '{0}'";
        if (pideDireccion)
        {
            IPAddress ip;
            if (!IPAddress.TryParse(direccion.Text.Trim(), out ip)) { Decir("Escribe la dirección desde la que estás conectado.", "Rojo"); return; }
            argumentos += " -MiDireccion '" + ip + "'";
        }
        string lista = redes.Text;
        Decir(yaInstalado ? "Actualizando…" : "Instalando… puede tardar un par de minutos.", "Suave");
        trabajando = true;
        Actualizar();
        try
        {
            await Task.Run(delegate
            {
                paquete.Sacar();
                File.WriteAllText(paquete.Ruta("redes-elegidas.txt"), lista, new UTF8Encoding(false));
            });
        }
        catch (Exception e) { trabajando = false; Actualizar(); Decir("No se pudo continuar: " + e.Message, "Rojo"); return; }
        var r = await Correr("instalar.ps1", string.Format(argumentos, paquete.Ruta("redes-elegidas.txt").Replace("'", "''")), 10);
        string bien = (yaInstalado ? "Listo. Beiton IDS quedó actualizado, con tu configuración como estaba." : "Listo. Beiton IDS está observando: todavía no bloquea a nadie.") +
            "\nEl panel está en el menú Inicio, y su icono, junto al reloj. Las versiones nuevas se instalan solas desde GitHub; se apaga en Ajustes.";
#endif
        Bien = r.Codigo == 0;
        if (Bien)
        {
            terminado = true;
            cerrar.Content = "Cerrar";
#if QUITAR
            hacer.Ver(false);
#else
            hacer.Content = "Abrir el panel";
#endif
            Actualizar();
            Decir(bien, "Verde");
            cerrar.Focus();
        }
        else Decir(r.Texto, "Rojo");
    }

    void AbrirPanel()
    {
#if !QUITAR
        string panel = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"BeitonIDS\Beiton-IDS.exe");
        try { using (Process.Start(new ProcessStartInfo(panel) { UseShellExecute = false })) { } Close(); }
        catch (System.ComponentModel.Win32Exception e) { Decir("No se pudo abrir el panel: " + e.Message, "Rojo"); }
#endif
    }

#if PRUEBA
    // <carpeta de capturas> [texto de redes]
    async Task Automatico(string[] args)
    {
        if (args.Length == 0) return;
        Diseno.Foto(this, Path.Combine(args[0], "1-inicio.png"));
        if (args.Length > 1) redes.Text = args[1];
#if !QUITAR
        if (pideDireccion) direccion.Text = "198.51.100.7";
#endif
        if (hacer.IsEnabled != ((string)hacer.Content != "Instalar")) File.WriteAllText(Path.Combine(args[0], "error.txt"), "El botón no debía estar así.");
        entrada.IsChecked = true;
        await Hacer();
        Diseno.Foto(this, Path.Combine(args[0], "2-final.png"));
        File.WriteAllText(Path.Combine(args[0], "mensaje.txt"), mensaje.Text, new UTF8Encoding(false));
        Close();
    }
#endif
}
