{ ... }:
{
  home.username = "sebe";
  home.homeDirectory = "/home/sebe";

  # use standalone home-manager
  programs.home-manager.enable = true;

  # set default apps
  xdg.mimeApps = {
    enable = true;

    defaultApplications = {
      "inode/directory" = "org.gnome.Nautilus.desktop";
      "image/jpeg" = "org.gnome.Loupe.desktop";
      "image/png" = "org.gnome.Loupe.desktop";
      "text/plain" = "org.gnome.TextEditor.desktop";
      "application/pdf" = "org.gnome.Papers.desktop";
      "text/html" = "io.github.zen_browser.zen.desktop";
      "x-scheme-handler/http" = "io.github.zen_browser.zen.desktop";
      "x-scheme-handler/https" = "io.github.zen_browser.zen.desktop";
      "x-scheme-handler/about" = "io.github.zen_browser.zen.desktop";
      "x-scheme-handler/unknown" = "io.github.zen_browser.zen.desktop";
      "x-scheme-handler/tg" = "org.telegram.desktop.desktop";
      "x-scheme-handler/tonsite" = "org.telegram.desktop.desktop";
      "x-scheme-handler/magnet" = "userapp-transmission-gtk-IOI5G3.desktop";
      "x-scheme-handler/tidal" = "tidal-hifi.desktop";
      "x-scheme-handler/discord-455712169795780630" = "discord-455712169795780630.desktop";
    };

    associations.added = {
      "x-scheme-handler/tg" = "org.telegram.desktop.desktop";
      "x-scheme-handler/tonsite" = "org.telegram.desktop.desktop";
      "application/pdf" = [
        "org.gnome.Evince.desktop"
        "org.gnome.Papers.desktop"
      ];
      "image/jpeg" = "org.gnome.Loupe.desktop";
      "text/plain" = "org.gnome.TextEditor.desktop";
      "image/png" = "org.gnome.Loupe.desktop";
      "x-scheme-handler/magnet" = [
        "userapp-transmission-gtk-WIC7G3.desktop"
        "userapp-transmission-gtk-IOI5G3.desktop"
      ];
      "x-scheme-handler/tidal" = "tidal-hifi.desktop";
    };
  };

  # use bluetooth device buttons for media control
  services.mpris-proxy.enable = true;

  programs.anyrun = {
    enable = true;
    config = {
      plugins = [
        "applications"
        "symbols"
        "translate"
        "websearch"
      ];
      x = {
        fraction = 0.5;
      };
      y = {
        fraction = 0.3;
      };
      width = {
        fraction = 0.3;
      };
      hideIcons = false;
      ignoreExclusiveZones = false;
      layer = "overlay";
      hidePluginInfo = false;
      closeOnClick = false;
      showResultsImmediately = false;
      maxEntries = null;
    };
    extraCss = ''
      .some_class {
        background: red;
      }
    '';

    extraConfigFiles."some-plugin.ron".text = ''
      Config(
        // for any other plugin
        // this file will be put in ~/.config/anyrun/some-plugin.ron
        // refer to docs of xdg.configFile for available options
      )
    '';
  };

  home.stateVersion = "24.05";
}
