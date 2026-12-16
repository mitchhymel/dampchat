import 'package:dampchat/media/platform/youtube_view.dart';
import 'package:dampchat/media/youtube_card.dart';
import 'package:dampchat/media/youtube_player_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('YouTube error codes map to refusals', () {
    expect(YoutubeRefusal.fromCode(150), YoutubeRefusal.onlyOnYoutube);
    expect(YoutubeRefusal.fromCode(101), YoutubeRefusal.onlyOnYoutube);
    expect(YoutubeRefusal.fromCode(100), YoutubeRefusal.unavailable);
    expect(YoutubeRefusal.fromCode(5), YoutubeRefusal.other);
    expect(YoutubeRefusal.onlyOnYoutube.message, contains('age-restricted'));
  });

  test('player page reports onError to the app', () {
    final html = youtubePlayerHtml();
    expect(html, contains("d.event === 'onError'"));
    expect(html, contains('DcYoutube.postMessage'));
    expect(html, contains('chrome.webview.postMessage({ytError: code})'));
  });

  Future<void> pump(WidgetTester tester, YoutubeRefusal refusal) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 225,
              child: RefusedVideo(
                refusal: refusal,
                thumbnail: Uri.parse('https://i.ytimg.com/vi/x/hqdefault.jpg'),
                url: 'https://www.youtube.com/watch?v=x',
              ),
            ),
          ),
        ),
      );

  testWidgets('age-restricted videos offer Watch on YouTube', (tester) async {
    await pump(tester, YoutubeRefusal.onlyOnYoutube);
    expect(find.text('Watch on YouTube'), findsOneWidget);
    expect(find.textContaining('age-restricted'), findsOneWidget);
  });

  testWidgets('removed videos have no button', (tester) async {
    await pump(tester, YoutubeRefusal.unavailable);
    expect(find.text('Watch on YouTube'), findsNothing);
  });
}
