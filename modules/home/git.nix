{ ... }:

{
  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "yeetologist";
        email = "71173561+yeetologist@users.noreply.github.com";
      };
      core = {
        autocrlf = "input";
      };
      credential = {
        "https://github.com".helper = [ "" "!gh-yeet auth git-credential" ];
        "https://gist.github.com".helper = [ "" "!gh-yeet auth git-credential" ];
      };
    };

    includes = [
      {
        condition = "gitdir:~/Documents/Github-proto/";
        contents = {
          user = {
            name = "prototemp";
            email = "133517350+prototemp@users.noreply.github.com";
          };
          credential = {
            "https://github.com".helper = [ "" "!gh-proto auth git-credential" ];
            "https://gist.github.com".helper = [ "" "!gh-proto auth git-credential" ];
          };
        };
      }
    ];
  };
}
