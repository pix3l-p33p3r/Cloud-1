{
  description = "Control-node shell for Cloud-1";

  inputs = {
    # git, gnumake, openssh, curl, xorriso, yamllint, jq.
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # ansible 2.18.7. Unstable ships 2.22, which will not manage Ubuntu 20.04.
    nixpkgs-ansible.url = "github:NixOS/nixpkgs/a683adc19ff5228af548c6539dbc3440509bfed3";
  };

  outputs =
    { nixpkgs, nixpkgs-ansible, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forEachSystem = nixpkgs.lib.genAttrs systems;
    in
    {
      devShells = forEachSystem (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          # Pinned attribute. Do not take pkgs.ansible from unstable.
          ansible = nixpkgs-ansible.legacyPackages.${system}.ansible;
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.git
              pkgs.gnumake
              pkgs.openssh
              pkgs.curl
              pkgs.xorriso
              pkgs.yamllint
              pkgs.jq
              ansible
            ];
          };
        }
      );
    };
}
