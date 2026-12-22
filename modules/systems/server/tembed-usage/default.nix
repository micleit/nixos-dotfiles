{ pkgs, inputs, ... }:
let
  agy = inputs.antigravity-nix.packages.${pkgs.stdenv.hostPlatform.system}.google-antigravity-cli;
in
{
  # The existing Cloudflare tunnel terminates at nginx's landing vhost.
  services.nginx.virtualHosts.landing.locations."= /v1/tembed-usage" = {
    proxyPass = "http://127.0.0.1:8798";
    extraConfig = ''
      limit_except GET { deny all; }
      proxy_pass_request_body off;
      proxy_set_header Content-Length "";
      proxy_set_header Authorization $http_authorization;
      proxy_read_timeout 5s;
      add_header Cache-Control "private, no-store" always;
      access_log off;
    '';
  };

  systemd.services.tembed-usage = {
    description = "T-Embed Codex and Antigravity subscription monitor";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    path = [
      pkgs.codex
      agy
      pkgs.coreutils
    ];
    environment.HOME = "/home/mic";
    serviceConfig = {
      User = "mic";
      Group = "users";
      LoadCredential = "viewer-key:/var/secrets/tembed-usage.key";
      ExecStart = "${pkgs.python3}/bin/python3 -u ${./bridge.py}";
      Restart = "on-failure";
      RestartSec = 15;
      UMask = "0077";
      PrivateTmp = true;
      StateDirectory = "tembed-usage";
      StateDirectoryMode = "0700";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ReadWritePaths = [
        "-/home/mic/.codex"
        "-/home/mic/.gemini"
        "-/home/mic/.cache"
        "-/home/mic/.config"
      ];
    };
  };
}
