{ pkgs, ... }:

{
  # Control-node tools. The servers are Ubuntu 20.04 (Python 3.8), and
  # ansible-core 2.19+ refuses to manage that interpreter. Nixpkgs ships
  # 2.22, so languages.ansible stays off. The pin lives in the venv below,
  # which is what `make` uses when this shell is active.
  packages = with pkgs; [
    git
    gnumake
    openssh
    curl
    xorriso
    yamllint
  ];

  languages.python = {
    enable = true;
    venv = {
      enable = true;
      requirements = ''
        ansible-core>=2.16,<2.19
        jinja2
      '';
    };
  };
}
