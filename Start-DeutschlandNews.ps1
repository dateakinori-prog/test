param(
  [int]$Port = 8765,
  [int]$CacheMinutes = 20,
  [switch]$OpenBrowser,
  [switch]$SelfTest
)

$ErrorActionPreference = "Stop"
$Script:Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Script:PublicDir = Join-Path $Script:Root "public"
$Script:FeedsPath = Join-Path $Script:Root "feeds.json"
$Script:CacheDir = Join-Path $Script:Root ".cache"
$Script:CacheFile = Join-Path $Script:CacheDir "news.json"

function Convert-HtmlToText {
  param([AllowNull()][string]$Value)

  if ([string]::IsNullOrWhiteSpace($Value)) {
    return ""
  }

  $text = $Value -replace "<!\[CDATA\[", "" -replace "\]\]>", ""
  $text = $text -replace "<script[\s\S]*?</script>", " "
  $text = $text -replace "<style[\s\S]*?</style>", " "
  $text = $text -replace "<[^>]+>", " "
  $text = [System.Net.WebUtility]::HtmlDecode($text)
  return (($text -replace "\s+", " ").Trim())
}

function Get-ChildText {
  param(
    [Parameter(Mandatory = $true)]$Node,
    [Parameter(Mandatory = $true)][string[]]$Names
  )

  foreach ($name in $Names) {
    foreach ($child in $Node.ChildNodes) {
      if ($child.LocalName -eq $name) {
        return $child.InnerText
      }
    }
  }

  return ""
}

function Get-AttrValue {
  param(
    [AllowNull()]$Node,
    [string]$Name
  )

  if ($null -eq $Node -or $null -eq $Node.Attributes) {
    return ""
  }

  $attr = $Node.Attributes[$Name]
  if ($null -eq $attr) {
    return ""
  }

  return [string]$attr.Value
}

function Get-NewsLink {
  param($Node)

  foreach ($child in $Node.ChildNodes) {
    if ($child.LocalName -eq "link") {
      $href = Get-AttrValue $child "href"
      $rel = Get-AttrValue $child "rel"
      if ($href -and (($rel -eq "") -or ($rel -eq "alternate"))) {
        return $href
      }
      if ($child.InnerText) {
        return $child.InnerText.Trim()
      }
    }
  }

  $guid = Get-ChildText $Node @("guid", "id")
  return $guid.Trim()
}

function Get-NewsImage {
  param($Node)

  foreach ($child in $Node.ChildNodes) {
    $url = Get-AttrValue $child "url"
    $type = Get-AttrValue $child "type"
    if (($child.LocalName -in @("content", "thumbnail")) -and $url -and ($child.NamespaceURI -match "media")) {
      return $url
    }
    if (($child.LocalName -eq "enclosure") -and $url -and ($type -match "^image/")) {
      return $url
    }
  }

  $description = Get-ChildText $Node @("description", "summary", "content", "encoded")
  $match = [regex]::Match($description, "<img[^>]+src=['""]([^'""]+)['""]", "IgnoreCase")
  if ($match.Success) {
    return $match.Groups[1].Value
  }

  return ""
}

function Convert-ToIsoDate {
  param([AllowNull()][string]$Value)

  if ([string]::IsNullOrWhiteSpace($Value)) {
    return ([DateTimeOffset]::UtcNow.UtcDateTime.ToString("o"))
  }

  try {
    return ([DateTimeOffset]::Parse($Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal)).UtcDateTime.ToString("o")
  }
  catch {
    return ([DateTimeOffset]::UtcNow.UtcDateTime.ToString("o"))
  }
}

function Get-NewsCategory {
  param(
    [string]$FeedCategory,
    [string]$Title,
    [string]$Summary
  )

  $text = ("{0} {1}" -f $Title, $Summary).ToLowerInvariant()
  $politics = "bundestag|bundesregierung|kanzler|minister|wahl|partei|koalition|opposition|haushalt|migration|steuer|regierung|gesetz|eu|nato|policy|election|parliament|minister"
  $economy = "wirtschaft|konjunktur|industrie|unternehmen|inflation|dax|boerse|borse|ezb|bundesbank|export|handel|arbeitsmarkt|energiepreis|steuer|budget|economy|inflation|market|trade|business"

  if ($text -match $economy -and $text -notmatch $politics) {
    return "economy"
  }
  if ($text -match $politics -and $text -notmatch $economy) {
    return "politics"
  }
  if ($FeedCategory -in @("politics", "economy")) {
    return $FeedCategory
  }
  return "politics"
}

function Convert-XmlToNewsItems {
  param(
    [Parameter(Mandatory = $true)][xml]$Xml,
    [Parameter(Mandatory = $true)]$Feed
  )

  $nodes = @()
  if ($Xml.DocumentElement.LocalName -eq "feed") {
    $nodes = @($Xml.SelectNodes("//*[local-name()='entry']"))
  }
  else {
    $nodes = @($Xml.SelectNodes("//*[local-name()='item']"))
  }

  $items = New-Object System.Collections.Generic.List[object]
  foreach ($node in $nodes) {
    $title = Convert-HtmlToText (Get-ChildText $node @("title"))
    $summary = Convert-HtmlToText (Get-ChildText $node @("description", "summary", "content", "encoded"))
    $link = Get-NewsLink $node
    $publishedAt = Convert-ToIsoDate (Get-ChildText $node @("pubDate", "published", "updated", "date"))
    $category = Get-NewsCategory $Feed.category $title $summary
    $imageUrl = Get-NewsImage $node

    if (-not [string]::IsNullOrWhiteSpace($title)) {
      $rawId = "{0}|{1}" -f $Feed.id, $link
      $itemId = ([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($rawId))) -replace "=+$", ""
      $items.Add([pscustomobject]@{
        id = $itemId
        title = $title
        summary = $summary
        url = $link
        imageUrl = $imageUrl
        publishedAt = $publishedAt
        category = $category
        source = [pscustomobject]@{
          id = $Feed.id
          name = $Feed.name
          category = $Feed.category
          language = $Feed.language
          weight = $Feed.weight
        }
      })
    }
  }

  return $items.ToArray()
}

function Read-Feeds {
  if (-not (Test-Path -LiteralPath $Script:FeedsPath)) {
    throw "feeds.json not found at $Script:FeedsPath"
  }

  $feeds = Get-Content -LiteralPath $Script:FeedsPath -Raw -Encoding UTF8 | ConvertFrom-Json
  return @($feeds)
}

function Get-FeedItems {
  param($Feed)

  $status = [pscustomobject]@{
    id = $Feed.id
    name = $Feed.name
    category = $Feed.category
    ok = $false
    count = 0
    message = ""
  }

  try {
    $response = Invoke-WebRequest -Uri $Feed.url -TimeoutSec 16 -UseBasicParsing -Headers @{
      "User-Agent" = "DeutschlandNewsDesk/1.0 (+local RSS reader)"
      "Accept" = "application/rss+xml, application/atom+xml, application/xml, text/xml, */*"
    }
    [xml]$xml = $response.Content
    $items = Convert-XmlToNewsItems $xml $Feed
    $status.ok = $true
    $status.count = @($items).Count
    return [pscustomobject]@{ items = @($items); status = $status }
  }
  catch {
    $status.message = $_.Exception.Message
    return [pscustomobject]@{ items = @(); status = $status }
  }
}

function Get-NewsData {
  param([switch]$ForceRefresh)

  if (-not $ForceRefresh -and (Test-Path -LiteralPath $Script:CacheFile)) {
    $cacheAge = (Get-Date) - (Get-Item -LiteralPath $Script:CacheFile).LastWriteTime
    if ($cacheAge.TotalMinutes -lt $CacheMinutes) {
      return (Get-Content -LiteralPath $Script:CacheFile -Raw -Encoding UTF8)
    }
  }

  if (-not (Test-Path -LiteralPath $Script:CacheDir)) {
    New-Item -ItemType Directory -Path $Script:CacheDir | Out-Null
  }

  $feeds = Read-Feeds
  $allItems = New-Object System.Collections.Generic.List[object]
  $statuses = New-Object System.Collections.Generic.List[object]

  foreach ($feed in $feeds) {
    $result = Get-FeedItems $feed
    foreach ($item in @($result.items)) {
      $allItems.Add($item)
    }
    $statuses.Add($result.status)
  }

  $seen = @{}
  $deduped = New-Object System.Collections.Generic.List[object]
  foreach ($item in $allItems) {
    $key = if ($item.url) { $item.url.ToLowerInvariant() } else { $item.title.ToLowerInvariant() }
    if (-not $seen.ContainsKey($key)) {
      $seen[$key] = $true
      $deduped.Add($item)
    }
  }

  $sorted = @($deduped | Sort-Object @{ Expression = { [DateTime]$_.publishedAt }; Descending = $true }, @{ Expression = { $_.source.weight }; Descending = $true })
  $payload = [pscustomobject]@{
    generatedAt = ([DateTimeOffset]::UtcNow.UtcDateTime.ToString("o"))
    cacheMinutes = $CacheMinutes
    feeds = $statuses
    count = $sorted.Count
    items = $sorted
  }

  $json = $payload | ConvertTo-Json -Depth 10
  Set-Content -LiteralPath $Script:CacheFile -Value $json -Encoding UTF8
  return $json
}

function Get-QueryMap {
  param([AllowNull()][string]$Query)

  $result = @{}
  if ([string]::IsNullOrWhiteSpace($Query)) {
    return $result
  }

  $clean = $Query.TrimStart("?")
  foreach ($pair in $clean.Split("&", [StringSplitOptions]::RemoveEmptyEntries)) {
    $parts = $pair.Split("=", 2)
    $name = [Uri]::UnescapeDataString($parts[0])
    $value = ""
    if ($parts.Count -gt 1) {
      $value = [Uri]::UnescapeDataString($parts[1])
    }
    $result[$name] = $value
  }
  return $result
}

function Send-Bytes {
  param(
    $Context,
    [byte[]]$Bytes,
    [string]$ContentType,
    [int]$StatusCode = 200
  )

  $Context.Response.StatusCode = $StatusCode
  $Context.Response.ContentType = $ContentType
  $Context.Response.ContentLength64 = $Bytes.Length
  $Context.Response.OutputStream.Write($Bytes, 0, $Bytes.Length)
  $Context.Response.Close()
}

function Send-Text {
  param(
    $Context,
    [string]$Text,
    [string]$ContentType,
    [int]$StatusCode = 200
  )

  $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
  Send-Bytes $Context $bytes "$ContentType; charset=utf-8" $StatusCode
}

function Get-ContentType {
  param([string]$Path)

  switch ([IO.Path]::GetExtension($Path).ToLowerInvariant()) {
    ".html" { return "text/html; charset=utf-8" }
    ".css" { return "text/css; charset=utf-8" }
    ".js" { return "text/javascript; charset=utf-8" }
    ".json" { return "application/json; charset=utf-8" }
    ".svg" { return "image/svg+xml" }
    ".png" { return "image/png" }
    ".ico" { return "image/x-icon" }
    default { return "application/octet-stream" }
  }
}

function Send-StaticFile {
  param($Context, [string]$RequestPath)

  $relative = [Uri]::UnescapeDataString($RequestPath.TrimStart("/"))
  if ([string]::IsNullOrWhiteSpace($relative)) {
    $relative = "index.html"
  }

  $relative = $relative -replace "/", [IO.Path]::DirectorySeparatorChar
  $path = [IO.Path]::GetFullPath((Join-Path $Script:PublicDir $relative))
  $publicRoot = [IO.Path]::GetFullPath($Script:PublicDir)

  if (-not $path.StartsWith($publicRoot, [StringComparison]::OrdinalIgnoreCase)) {
    Send-Text $Context "Forbidden" "text/plain" 403
    return
  }

  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
    Send-Text $Context "Not found" "text/plain" 404
    return
  }

  Send-Bytes $Context ([IO.File]::ReadAllBytes($path)) (Get-ContentType $path)
}

function Invoke-SelfTest {
  $feed = [pscustomobject]@{ id = "test"; name = "Test Feed"; category = "economy"; language = "de"; weight = 1 }
  [xml]$rss = @"
<rss version="2.0">
  <channel>
    <item>
      <title>Deutsche Wirtschaft wächst leicht</title>
      <link>https://example.test/wirtschaft</link>
      <description><![CDATA[<p>Konjunktur und Industrie legen zu.</p>]]></description>
      <pubDate>Tue, 26 May 2026 07:00:00 GMT</pubDate>
    </item>
  </channel>
</rss>
"@
  [xml]$atom = @"
<feed xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <title>Bundestag debattiert neues Gesetz</title>
    <link href="https://example.test/politik" rel="alternate" />
    <summary>Regierung und Opposition reagieren.</summary>
    <updated>2026-05-26T08:30:00Z</updated>
  </entry>
</feed>
"@

  $rssItems = Convert-XmlToNewsItems $rss $feed
  $atomItems = Convert-XmlToNewsItems $atom $feed
  if (@($rssItems).Count -ne 1) { throw "RSS parse failed" }
  if (@($atomItems).Count -ne 1) { throw "Atom parse failed" }
  if ($rssItems[0].category -ne "economy") { throw "Economy classification failed" }
  if ($atomItems[0].category -ne "politics") { throw "Politics classification failed" }

  Write-Host "Self-test passed: RSS/Atom parsing and classification are working."
}

if ($SelfTest) {
  Invoke-SelfTest
  exit 0
}

if (-not (Test-Path -LiteralPath $Script:PublicDir -PathType Container)) {
  throw "public folder not found at $Script:PublicDir"
}

$listener = [System.Net.HttpListener]::new()
$prefix = "http://localhost:$Port/"
$listener.Prefixes.Add($prefix)
$listener.Start()

Write-Host ""
Write-Host "Deutschland News Desk is running."
Write-Host "Open: $prefix"
Write-Host "Press Ctrl+C to stop."
Write-Host ""

if ($OpenBrowser) {
  Start-Process $prefix | Out-Null
}

try {
  while ($listener.IsListening) {
    $context = $listener.GetContext()
    $path = $context.Request.Url.AbsolutePath

    try {
      if ($path -eq "/api/news") {
        $query = Get-QueryMap $context.Request.Url.Query
        $force = $query.ContainsKey("refresh") -and $query["refresh"] -eq "1"
        $json = Get-NewsData -ForceRefresh:$force
        Send-Text $context $json "application/json"
      }
      elseif ($path -eq "/api/health") {
        Send-Text $context (@{ ok = $true; generatedAt = [DateTimeOffset]::UtcNow.UtcDateTime.ToString("o") } | ConvertTo-Json) "application/json"
      }
      else {
        Send-StaticFile $context $path
      }
    }
    catch {
      Send-Text $context (@{ ok = $false; error = $_.Exception.Message } | ConvertTo-Json) "application/json" 500
    }
  }
}
finally {
  if ($listener.IsListening) {
    $listener.Stop()
  }
  $listener.Close()
}
