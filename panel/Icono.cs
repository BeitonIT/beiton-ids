// El icono junto al reloj. Lo arranca una tarea de Windows cuando entra un administrador; avisa aunque el panel esté cerrado.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

static class Icono
{
    public static int Correr()
    {
        bool primero;
        using (new Mutex(true, "BeitonIDS-icono", out primero))     // uno por sesión
        {
            if (!primero) return 0;
            Application.EnableVisualStyles();
            string programa = Assembly.GetExecutingAssembly().Location;
            var vigia = new Vigia(Path.GetDirectoryName(programa));
            var menu = new ContextMenuStrip();
            menu.Items.Add("Abrir el panel", null, delegate { Abrir(programa); });
            menu.Items.Add("Cerrar el icono", null, delegate { Application.Exit(); });
            using (var dibujo = System.Drawing.Icon.ExtractAssociatedIcon(programa))
            using (var icono = new NotifyIcon { Icon = dibujo, Text = "Beiton IDS", ContextMenuStrip = menu, Visible = true })
            using (var reloj = new System.Windows.Forms.Timer { Interval = 15000 })
            {
                icono.MouseClick += delegate(object s, MouseEventArgs e) { if (e.Button == MouseButtons.Left) Abrir(programa); };
                icono.BalloonTipClicked += delegate { Abrir(programa); };
                EventHandler revisar = delegate
                {
                    try
                    {
                        string texto = vigia.Revisar();
                        icono.Text = vigia.Nuevos == 0 ? "Beiton IDS" : "Beiton IDS: " + vigia.Nuevos + (vigia.Nuevos == 1 ? " aviso nuevo" : " avisos nuevos");
                        if (texto != null) { icono.ShowBalloonTip(10000, "Beiton IDS", texto, ToolTipIcon.Warning); return; }
                        texto = vigia.RevisarVersion(Assembly.GetExecutingAssembly().GetName().Version, DateTime.Now);
                        if (texto != null) icono.ShowBalloonTip(10000, "Beiton IDS", texto, ToolTipIcon.Info);
                    }
                    catch (IOException) { icono.Text = "Beiton IDS: no se pudo leer el registro"; }
                    catch (UnauthorizedAccessException) { icono.Text = "Beiton IDS: no se pudo leer el registro"; }
                };
                reloj.Tick += revisar;
                revisar(null, null);
                reloj.Start();
                Application.Run();
                icono.Visible = false;
            }
            return 0;
        }
    }

    // Se lo pide al escritorio, no lo abre él: así Windows pide el permiso de administrador como siempre.
    public static void Abrir(string que)
    {
        string explorador = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe");
        using (Process.Start(new ProcessStartInfo(explorador, "\"" + que + "\"") { UseShellExecute = false })) { }
    }
}
