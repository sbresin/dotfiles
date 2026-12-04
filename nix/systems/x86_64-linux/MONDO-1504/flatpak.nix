{ ... }:
{
  services.flatpak = {
    enable = true;
    update.auto = {
      enable = true;
      onCalendar = "weekly";
    };
    overrides = {
      global = {
        # Force Wayland by default
        Context.sockets = [
          "wayland"
          "!x11"
          "!fallback-x11"
        ];

        Environment = {
          # Fix un-themed cursor in some Wayland apps
          XCURSOR_PATH = "/run/host/user-share/icons:/run/host/share/icons";

          # Force correct theme for some GTK apps
          GTK_THEME = "Adwaita:dark";
        };
      };
    };
    packages = [
      # tools
      "com.github.tchx84.Flatseal"
      # desktop apps
      "org.telegram.desktop"
      # browsers
      "org.mozilla.firefox"
      "io.github.zen_browser.zen"
      "io.github.ungoogled_software.ungoogled_chromium"
      "com.google.Chrome"
      # media
      {
        appId = "com.prodigytech.jellybox";
        origin = "jellybox";
        flatpakref = "https://flatpak.jellybox.app/jellybox.flatpakref";
        sha256 = "14flc1lrrxfqcs5zl3kf40vdyhy19m9vk69kfpp084242gp9p2ka";
      }
      # proprietary
      "com.slack.Slack"
    ];
  };
}
