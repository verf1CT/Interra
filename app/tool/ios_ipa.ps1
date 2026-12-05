# скачать IPA последней сборки CI (github release build-N) для установки через Sideloadly
#   pwsh app/tool/ios_ipa.ps1 [путь]
# по умолчанию кладёт рядом с Sideloadly, тот помнит путь и ставит его же
param([string]$Out = 'C:\Sideloadly\interra-ios.ipa')

$ErrorActionPreference = 'Stop'
$rel = gh release list -L 1 --json tagName,name,createdAt | ConvertFrom-Json
$tag = $rel[0].tagName
gh release download $tag -p interra-ios.ipa -O $Out --clobber
$commit = gh api "repos/{owner}/{repo}/git/ref/tags/$tag" --jq '.object.sha'
Write-Output "$($rel[0].name), $tag, коммит $($commit.Substring(0, 7)) -> $Out"
