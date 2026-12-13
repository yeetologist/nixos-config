{ ... }:

{
  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "Bahrul Alam Malindo";
        email = "bahrulmalindo10@gmail.com";
      };
      core = {
        autocrlf = "input";
      };
    };
  };
}
