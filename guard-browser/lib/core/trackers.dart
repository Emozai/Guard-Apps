import 'dart:convert';

/// Advertising and tracking domains blocked when they are loaded by a
/// different site. A domain also covers its subdomains.
///
/// This is a compact list of the largest ad networks, analytics trackers,
/// data brokers and session recorders. It deliberately leaves out services
/// whose blocking commonly breaks sites (video players, sign-in, consent
/// banners, payment and CDN hosts).
class Trackers {
  Trackers._();

  static const domains = <String>[
    // Google advertising and analytics
    'doubleclick.net', 'googlesyndication.com', 'googleadservices.com',
    'google-analytics.com', 'googletagmanager.com', 'googletagservices.com',
    'adservice.google.com', 'app-measurement.com',
    // Meta, X, LinkedIn, TikTok, Snap, Pinterest, Microsoft, Yandex pixels
    'connect.facebook.net', 'pixel.facebook.com', 'an.facebook.com',
    'ads-twitter.com', 'analytics.twitter.com', 'ads-api.twitter.com',
    'px.ads.linkedin.com', 'snap.licdn.com', 'ads.linkedin.com',
    'analytics.tiktok.com', 'ads.tiktok.com', 'business-api.tiktok.com',
    'sc-static.net', 'tr.snapchat.com', 'ct.pinterest.com',
    'bat.bing.com', 'clarity.ms', 'c.bing.com', 'mc.yandex.ru', 'an.yandex.ru',
    // Amazon, Criteo, The Trade Desk and other ad exchanges
    'amazon-adsystem.com', 'aax.amazon-adsystem.com', 'criteo.com',
    'criteo.net', 'adsrvr.org', 'adnxs.com', 'rubiconproject.com',
    'pubmatic.com', 'openx.net', 'casalemedia.com', 'indexww.com',
    'bidswitch.net', 'smartadserver.com', 'adform.net', 'serving-sys.com',
    'mathtag.com', 'contextweb.com', 'districtm.io', 'sovrn.com', 'lijit.com',
    '33across.com', 'triplelift.com', '3lift.com', 'sharethrough.com',
    'yieldmo.com', 'gumgum.com', 'teads.tv', 'media.net', 'adroll.com',
    'yahoo-ads.com', 'ads.yahoo.com', 'analytics.yahoo.com', 'advertising.com',
    'adtechus.com', 'yieldlab.net', 'adition.com', 'improvedigital.com',
    'smaato.net', 'inmobi.com', 'mopub.com', 'applovin.com', 'unityads.unity3d.com',
    'adcolony.com', 'vungle.com', 'chartboost.com', 'ironsrc.mobi',
    'spotxchange.com', 'spotx.tv', 'springserve.com', 'stickyadstv.com',
    'innovid.com', 'tremorhub.com', 'undertone.com', 'kargo.com',
    'onetag-sys.com', 'richaudience.com', 'seedtag.com', 'emxdgt.com',
    'synacor.com', 'zedo.com', 'adhigh.net', 'admixer.net', 'adkernel.com',
    // Content recommendation / native ads
    'taboola.com', 'taboolasyndication.com', 'outbrain.com', 'outbrainimg.com',
    'zemanta.com', 'revcontent.com', 'mgid.com', 'zergnet.com', 'nativo.com',
    'plista.com', 'ligatus.com',
    // Pop-ups and aggressive ad networks
    'propellerads.com', 'popads.net', 'popcash.net', 'adcash.com',
    'exoclick.com', 'trafficjunky.net', 'juicyads.com', 'adsterra.com',
    'hilltopads.net', 'clickadu.com', 'a-ads.com', 'adskeeper.com',
    // Verification and measurement
    'moatads.com', 'doubleverify.com', 'adsafeprotected.com',
    'scorecardresearch.com', 'quantserve.com', 'quantcount.com',
    'imrworldwide.com', 'chartbeat.com', 'chartbeat.net', 'parsely.com',
    'parse.ly', 'comscore.com', 'statcounter.com', 'histats.com',
    'adlightning.com', 'confiant-integrations.net', 'iasds01.com',
    // Data brokers, identity and audience platforms
    'demdex.net', 'omtrdc.net', 'everesttech.net', 'krxd.net', 'bluekai.com',
    'exelator.com', 'agkn.com', 'tapad.com', 'liadm.com', 'crwdcntrl.net',
    'rlcdn.com', 'eyeota.net', 'id5-sync.com', 'permutive.com',
    'permutive.app', 'lotame.com', 'adsymptotic.com', 'rfihub.com',
    'ipredictive.com', 'simpli.fi', 'semasio.net', 'zeotap.com',
    'intentiq.com', 'tribalfusion.com', 'dotomi.com', 'cquotient.com',
    'bounceexchange.com', 'bouncex.net', 'listrakbi.com', 'pippio.com',
    'mookie1.com', 'ml314.com', 'adgrx.com',
    // Session recording and product analytics
    'hotjar.com', 'hotjar.io', 'fullstory.com', 'mouseflow.com',
    'crazyegg.com', 'luckyorange.com', 'luckyorange.net', 'inspectlet.com',
    'smartlook.com', 'sessioncam.com', 'clicktale.net', 'contentsquare.net',
    'quantummetric.com', 'logrocket.io', 'mixpanel.com', 'amplitude.com',
    'heapanalytics.com', 'segment.io', 'kissmetrics.io', 'nr-data.net',
    'pendo.io', 'woopra.com',
    // Mobile attribution
    'adjust.com', 'appsflyer.com', 'kochava.com', 'branch.io',
    'singular.net',
    // Tag managers and marketing pixels
    'tealiumiq.com', 'tiqcdn.com', 'ensighten.com', 'adobedtm.com',
    'mxpnl.com', 'pardot.com', 'marketo.net', 'hubspot.net', 'hs-analytics.net',
    'hs-scripts.com', 'hsadspixel.net', 'ads.reddit.com', 'alb.reddit.com',
    'pixel.quora.com', 'addthis.com', 'sharethis.com', 'disqusads.com',
  ];

  static final Set<String> _set = domains.toSet();

  /// The list entry that [host] falls under, or null if it isn't a tracker.
  static String? matchEntry(String host) {
    var h = host.toLowerCase();
    while (true) {
      if (_set.contains(h)) return h;
      final dot = h.indexOf('.');
      if (dot < 0) return null;
      h = h.substring(dot + 1);
    }
  }

  static bool isTracker(String host) => matchEntry(host) != null;

  static const _twoPartSuffixes = {
    'co.uk', 'org.uk', 'ac.uk', 'gov.uk', 'com.au', 'net.au', 'org.au',
    'co.nz', 'co.jp', 'ne.jp', 'or.jp', 'co.kr', 'com.br', 'com.mx',
    'com.ar', 'com.tr', 'com.cn', 'com.hk', 'com.sg', 'com.tw', 'co.in',
    'co.za', 'co.id', 'com.my', 'com.ph', 'com.vn', 'co.il', 'com.ua',
  };

  /// Approximate "site" of a host: "news.bbc.co.uk" -> "bbc.co.uk".
  static String site(String host) {
    final labels = host.toLowerCase().split('.');
    if (labels.length <= 2) return labels.join('.');
    final lastTwo = labels.sublist(labels.length - 2).join('.');
    final take = _twoPartSuffixes.contains(lastTwo) ? 3 : 2;
    return labels.sublist(labels.length - take).join('.');
  }

  /// Trackers among [resourceHosts] that a page on [pageHost] loaded from
  /// other sites, i.e. what the blocker stops on that page.
  static Set<String> thirdPartyTrackers(
      Iterable<String> resourceHosts, String pageHost) {
    final pageSite = site(pageHost);
    return {
      for (final h in resourceHosts)
        if (isTracker(h) && site(h) != pageSite) h.toLowerCase(),
    };
  }

  /// JavaScript that lists the hosts of everything a page references.
  /// Used to show which trackers a page tried to load.
  static const resourceScanScript = '''
(function () {
  var hosts = {};
  function add(u) {
    try { var h = new URL(u, location.href).hostname; if (h) hosts[h] = 1; } catch (e) {}
  }
  var els = document.querySelectorAll('script[src],iframe[src],img[src],embed[src],source[src],link[href]');
  for (var i = 0; i < els.length; i++) { add(els[i].src || els[i].href || els[i].getAttribute('src')); }
  try { performance.getEntriesByType('resource').forEach(function (r) { add(r.name); }); } catch (e) {}
  return JSON.stringify(Object.keys(hosts));
})()''';

  /// Decodes the scan result. Android returns the JSON string encoded a
  /// second time ("\"[...]\""); iOS returns it as-is.
  static List<String> decodeScanResult(Object? result) {
    Object? value = result;
    for (var i = 0; i < 3 && value is String; i++) {
      try {
        value = jsonDecode(value);
      } catch (_) {
        return const [];
      }
    }
    if (value is List) return value.whereType<String>().toList();
    return const [];
  }
}
