enum SearchEngine {
  duckDuckGo('DuckDuckGo', 'https://duckduckgo.com/?q=%s', 'Doesn\'t track you'),
  startpage('Startpage', 'https://www.startpage.com/do/search?query=%s',
      'Google results without tracking'),
  brave('Brave Search', 'https://search.brave.com/search?q=%s',
      'Independent, private'),
  google('Google', 'https://www.google.com/search?q=%s', null),
  bing('Bing', 'https://www.bing.com/search?q=%s', null),
  ecosia('Ecosia', 'https://www.ecosia.org/search?q=%s', 'Plants trees');

  const SearchEngine(this.label, this.template, this.note);

  final String label;
  final String template;
  final String? note;

  Uri searchUri(String query) =>
      Uri.parse(template.replaceFirst('%s', Uri.encodeQueryComponent(query)));
}
