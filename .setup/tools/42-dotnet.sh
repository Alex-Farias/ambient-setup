# desc: .NET SDK (LTS) para C# e F#
# aliases: csharp fsharp net
# hosts: nuget.org
# check: dotnet --version
apt_install libicu-dev
curl -fsSL https://dot.net/v1/dotnet-install.sh | bash -s -- --channel LTS --install-dir /opt/dotnet
link /opt/dotnet/dotnet
