using System;
using System.Threading;
using System.Windows;

namespace AudioOutputControl
{
    public partial class App : Application
    {
        private Mutex _singleInstanceMutex;

        protected override void OnStartup(StartupEventArgs e)
        {
            base.OnStartup(e);

            // CLI mode (Stream Deck etc.): run the command headless and exit.
            if (e.Args.Length > 0)
            {
                int exitCode = Cli.CommandLine.Run(e.Args);
                Shutdown(exitCode);
                return;
            }

            // GUI mode: single instance.
            _singleInstanceMutex = new Mutex(true, "AudioOutputControl.SingleInstance", out bool createdNew);
            if (!createdNew)
            {
                Shutdown(0);
                return;
            }

            var window = new MainWindow();
            MainWindow = window;
            window.Show();
        }

        protected override void OnExit(ExitEventArgs e)
        {
            _singleInstanceMutex?.Dispose();
            base.OnExit(e);
        }
    }
}
