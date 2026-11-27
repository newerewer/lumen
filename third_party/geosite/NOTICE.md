# geosite-anthropic

`core/geosite-anthropic.srs` (and its copy in `Lumen.app/Contents/Resources/core/`) is the
`geosite-anthropic` rule-set from **SagerNet/sing-geosite**
(https://github.com/SagerNet/sing-geosite, branch `rule-set`), compiled from the `anthropic`
list of **v2fly/domain-list-community** (https://github.com/v2fly/domain-list-community,
`data/anthropic`).

- License of the domain list: MIT, © V2Ray / v2fly contributors —
  https://github.com/v2fly/domain-list-community/blob/master/LICENSE
- The bundled file is only the starting copy. Once a day the Lumen core downloads the current
  file through the user's proxy, checks that it decodes and contains `anthropic.com` and
  `claude.ai`, and only then replaces it.
