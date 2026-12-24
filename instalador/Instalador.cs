// Ventana de Beiton IDS. Un solo código para dos programas: el que instala y, con QUITAR, el que desinstala.
// No decide nada: saca los scripts de paquete\ que lleva dentro, los corre y muestra lo que contestan.
// Con PRUEBA se compila para las pruebas: no pide permisos, usa una carpeta temporal y se maneja solo.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;

static class Programa
{
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool MoveFileEx(string origen, string destino, int opciones);

    [STAThread]
    static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
#if QUITAR && !PRUEBA
        // Está dentro de la carpeta que se va a borrar: sigue desde una copia y Windows la borra al reiniciar.
        if (args.Length == 0)
        {
            string carpeta = Paquete.NuevaCarpeta("quitar");
            string copia = Path.Combine(carpeta, "Quitar.exe");
            File.Copy(Application.ExecutablePath, copia);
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
        using (var paquete = new Paquete())
        {
            var ventana = new Ventana(paquete, args);
            Application.Run(ventana);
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

sealed class Ventana : Form
{
    readonly Paquete paquete;
    readonly TextBox redes = new TextBox();
    readonly Label pideDireccion = new Label();
    readonly TextBox direccion = new TextBox();
    readonly CheckBox entrada = new CheckBox();
    readonly TextBox mensaje = new TextBox();
    readonly ProgressBar avance = new ProgressBar();
    readonly Button hacer = new Button();
    readonly Button cerrar = new Button();
    bool trabajando;
    bool terminado;
#if !QUITAR
    readonly Label alInstalar, actualiza, tituloRedes, textoRedes;
    bool yaInstalado;
#endif
    public bool Bien;

    static readonly Color Rojo = Color.FromArgb(170, 30, 30);
    static readonly Color Verde = Color.FromArgb(20, 110, 50);

    public Ventana(Paquete paquete, string[] args)
    {
        this.paquete = paquete;
        Font = new Font("Segoe UI", 9.75f);
        AutoScaleDimensions = new SizeF(96, 96);
        AutoScaleMode = AutoScaleMode.Dpi;
        BackColor = Color.White;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        AutoSize = true;
        AutoSizeMode = AutoSizeMode.GrowAndShrink;

        var todo = new TableLayoutPanel { AutoSize = true, ColumnCount = 1, Padding = new Padding(20, 16, 20, 16), Dock = DockStyle.Fill };
        Controls.Add(todo);
        // Con renglón fijo: si no, lo que empieza oculto aparece al final, debajo de los botones.
        int renglon = 0;
        Action<Control> agregar = c => todo.Controls.Add(c, 0, renglon++);

#if QUITAR
        Text = "Quitar Beiton IDS";
        agregar(Texto("Quitar Beiton IDS", 15, FontStyle.Bold));
        agregar(Texto("Se quitan el servicio, sus bloqueos en el firewall y su carpeta con los registros. " +
            "La auditoría de Windows regresa a como estaba. Las reglas del firewall que no son de Beiton IDS no se tocan.", 0, FontStyle.Regular));
        hacer.Text = "Quitar";
#else
        Text = "Instalar Beiton IDS";
        agregar(Texto("Instalar Beiton IDS", 15, FontStyle.Bold));
        agregar(alInstalar = Texto("Vigila los intentos fallidos de entrar a este equipo. Al instalar solo observa: todavía no bloquea a nadie.", 0, FontStyle.Regular));
        actualiza = Texto("Beiton IDS ya está en este equipo. Se ponen los programas nuevos; los bloqueos, los ajustes y las redes seguras se quedan como están.", 0, FontStyle.Regular);
        actualiza.Visible = false;
        agregar(actualiza);
        agregar(tituloRedes = Texto("Redes seguras", 0, FontStyle.Bold));
        agregar(textoRedes = Texto("Nunca se bloquean. Ya está la red de este equipo; agrega, una por renglón, las direcciones de internet desde donde se administra (oficina, casa).", 0, FontStyle.Regular));
        redes.Multiline = true;
        redes.AcceptsReturn = true;
        redes.ScrollBars = ScrollBars.Vertical;
        redes.WordWrap = false;
        redes.Font = new Font("Consolas", 10f);
        redes.Size = new Size(500, 110);
        redes.AccessibleName = "Redes seguras";
        redes.Margin = new Padding(3, 3, 3, 10);
        agregar(redes);

        pideDireccion.AutoSize = true;
        pideDireccion.MaximumSize = new Size(500, 0);
        pideDireccion.Text = "No se pudo saber desde qué dirección estás conectado. Escríbela aquí:";
        pideDireccion.Visible = false;
        agregar(pideDireccion);
        direccion.Width = 260;
        direccion.AccessibleName = "Tu dirección";
        direccion.Visible = false;
        agregar(direccion);

        entrada.AutoSize = true;
        entrada.MaximumSize = new Size(500, 0);
        entrada.Text = "Puedo entrar a este equipo aunque falle la red\n(con su teclado y pantalla, o por consola).";
        entrada.CheckedChanged += delegate { Actualizar(); };
        agregar(entrada);
        hacer.Text = "Instalar";
#endif

        mensaje.Multiline = true;
        mensaje.ReadOnly = true;
        mensaje.BorderStyle = BorderStyle.None;
        mensaje.BackColor = Color.White;
        mensaje.ScrollBars = ScrollBars.Vertical;
        mensaje.Size = new Size(500, 84);
        mensaje.Margin = new Padding(3, 10, 3, 3);
        mensaje.AccessibleName = "Resultado";
        mensaje.Visible = false;
        mensaje.TabStop = false;
        agregar(mensaje);
        avance.Style = ProgressBarStyle.Marquee;
        avance.Size = new Size(500, 8);
        avance.Margin = new Padding(3, 10, 3, 3);
        avance.Visible = false;
        agregar(avance);

        var botones = new FlowLayoutPanel { AutoSize = true, FlowDirection = FlowDirection.RightToLeft, Anchor = AnchorStyles.Right, Margin = new Padding(0, 14, 0, 0) };
        foreach (var b in new[] { cerrar, hacer })
        {
            b.AutoSize = true;
            b.MinimumSize = new Size(100, 32);
            b.FlatStyle = FlatStyle.System;
            botones.Controls.Add(b);
        }
        hacer.TabIndex = 0;
        cerrar.TabIndex = 1;
        cerrar.Text = "Cancelar";
        cerrar.Click += delegate { Close(); };
        hacer.Click += async delegate { if (Bien) AbrirPanel(); else await Hacer(); };
        agregar(botones);
        CancelButton = cerrar;

        FormClosing += delegate(object s, FormClosingEventArgs e)
        {
            // Cerrar a media instalación la dejaría incompleta.
            if (trabajando && e.CloseReason == CloseReason.UserClosing) e.Cancel = true;
        };
        Shown += async delegate
        {
            await Preparar();
#if PRUEBA
            await Automatico(args);
#endif
        };
        Actualizar();
    }

    static Label Texto(string texto, float tamano, FontStyle estilo)
    {
        return new Label
        {
            Text = texto, AutoSize = true, MaximumSize = new Size(500, 0), Margin = new Padding(3, 3, 3, 8),
            Font = new Font("Segoe UI", tamano > 0 ? tamano : 9.75f, estilo)
        };
    }

    void Actualizar()
    {
        bool libre = !trabajando && !terminado;
        redes.Enabled = direccion.Enabled = entrada.Enabled = libre;
#if QUITAR
        hacer.Enabled = libre;
#else
        hacer.Enabled = Bien || (libre && (entrada.Checked || yaInstalado));
#endif
        cerrar.Enabled = !trabajando;
        avance.Visible = trabajando;
        ControlBox = !trabajando;
    }

    void Decir(string texto, Color color)
    {
        mensaje.ForeColor = color;
        mensaje.Text = texto.Replace("\r\n", "\n").Replace("\n", "\r\n");
        mensaje.Visible = true;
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
            yaInstalado = actualiza.Visible = true;
            alInstalar.Visible = tituloRedes.Visible = textoRedes.Visible = redes.Visible = entrada.Visible = false;
            hacer.Text = "Actualizar";
            Actualizar();
            return;
        }
        // 0 = lista propuesta; 3 = igual, pero falta saber desde dónde está conectada la persona.
        if (r.Codigo == 0 || r.Codigo == 3) redes.Text = r.Texto.Replace("\r\n", "\n").Replace("\n", "\r\n") + "\r\n";
        else Decir("No se pudo leer la red de este equipo; escríbela tú. " + r.Texto, Rojo);
        pideDireccion.Visible = direccion.Visible = r.Codigo == 3;
        redes.Select(redes.TextLength, 0);
#endif
    }

    async Task Hacer()
    {
#if QUITAR
        Decir("Quitando…", Color.Black);
        var r = await Correr("desinstalar.ps1", "", 10);
        string bien = "Listo. Beiton IDS ya no está en este equipo.";
#else
        string argumentos = "-TengoOtraEntrada -Redes '{0}'";
        if (direccion.Visible)
        {
            IPAddress ip;
            if (!IPAddress.TryParse(direccion.Text.Trim(), out ip)) { Decir("Escribe la dirección desde la que estás conectado.", Rojo); return; }
            argumentos += " -MiDireccion '" + ip + "'";
        }
        string lista = redes.Text;
        Decir(yaInstalado ? "Actualizando…" : "Instalando… puede tardar un par de minutos.", Color.Black);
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
        catch (Exception e) { trabajando = false; Actualizar(); Decir("No se pudo continuar: " + e.Message, Rojo); return; }
        var r = await Correr("instalar.ps1", string.Format(argumentos, paquete.Ruta("redes-elegidas.txt").Replace("'", "''")), 10);
        string bien = yaInstalado ? "Listo. Beiton IDS quedó actualizado, con tu configuración como estaba.\n\nEl panel está en el menú Inicio: «Beiton IDS»." :
            "Listo. Beiton IDS está observando: todavía no bloquea a nadie.\n\n" +
            "El panel está en el menú Inicio: «Beiton IDS».";
#endif
        Bien = r.Codigo == 0;
        if (Bien)
        {
            terminado = true;
            cerrar.Text = "Cerrar";
#if QUITAR
            hacer.Visible = false;
#else
            hacer.Text = "Abrir el panel";
#endif
            Actualizar();
            Decir(bien, Verde);
            cerrar.Focus();
        }
        else Decir(r.Texto, Rojo);
    }

    void AbrirPanel()
    {
#if !QUITAR
        string panel = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"BeitonIDS\Beiton-IDS.exe");
        try { Process.Start(new ProcessStartInfo(panel) { UseShellExecute = false }); Close(); }
        catch (System.ComponentModel.Win32Exception e) { Decir("No se pudo abrir el panel: " + e.Message, Rojo); }
#endif
    }

#if PRUEBA
    // Las pruebas la abren fuera de la pantalla y sin robar el teclado: <carpeta de capturas> [texto de redes]
    protected override bool ShowWithoutActivation { get { return true; } }

    async Task Automatico(string[] args)
    {
        if (args.Length == 0) return;
        Foto(args[0], "1-inicio");
        if (args.Length > 1) redes.Text = args[1];
        if (direccion.Visible) direccion.Text = "198.51.100.7";
        if (hacer.Enabled != (hacer.Text != "Instalar")) File.WriteAllText(Path.Combine(args[0], "error.txt"), "El botón no debía estar así.");
        entrada.Checked = true;
        await Hacer();
        Foto(args[0], "2-final");
        File.WriteAllText(Path.Combine(args[0], "mensaje.txt"), mensaje.Text, new UTF8Encoding(false));
        Close();
    }

    void Foto(string carpeta, string nombre)
    {
        Refresh();
        using (var b = new Bitmap(Width, Height))
        {
            DrawToBitmap(b, new Rectangle(0, 0, Width, Height));
            b.Save(Path.Combine(carpeta, nombre + ".png"));
        }
    }

    protected override void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        if (Environment.GetCommandLineArgs().Length > 1) { ShowInTaskbar = false; Location = new Point(-20000, -20000); }
    }
#endif
}
