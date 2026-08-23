using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.Serialization;
using System.Runtime.Serialization.Json;

namespace AudioOutputControl
{
    /// <summary>Persisted user settings (%APPDATA%\AudioOutputControl\settings.json).</summary>
    [DataContract]
    public class Settings
    {
        [DataMember(EmitDefaultValue = false)]
        public double? WidgetLeft { get; set; }

        [DataMember(EmitDefaultValue = false)]
        public double? WidgetTop { get; set; }

        [DataMember]
        public bool WidgetVisible { get; set; }

        /// <summary>Opt-in: re-parent the widget into the desktop layer so Win+D does not hide it.</summary>
        [DataMember]
        public bool AttachToDesktop { get; set; }

        /// <summary>App keys (lower-case process name / "#system") pinned to the widget.</summary>
        [DataMember(EmitDefaultValue = false)]
        public List<string> PinnedApps { get; set; }

        private static string FilePath =>
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                         "AudioOutputControl", "settings.json");

        public static Settings Load()
        {
            try
            {
                if (File.Exists(FilePath))
                {
                    using (var stream = File.OpenRead(FilePath))
                    {
                        var serializer = new DataContractJsonSerializer(typeof(Settings));
                        if (serializer.ReadObject(stream) is Settings loaded)
                        {
                            return loaded;
                        }
                    }
                }
            }
            catch
            {
                // Corrupt or unreadable settings: fall back to defaults.
            }
            return new Settings();
        }

        public void Save()
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(FilePath));
                using (var stream = File.Create(FilePath))
                {
                    new DataContractJsonSerializer(typeof(Settings)).WriteObject(stream, this);
                }
            }
            catch
            {
                // Settings are best-effort; never crash the app over them.
            }
        }
    }
}
