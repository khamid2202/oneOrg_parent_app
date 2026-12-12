import 'package:flutter/material.dart';

/// Emojis for the chat, so nobody has to look for them on their keyboard.
/// Drawn with the phone's own emoji font.
const _emojis =
    '😊 🙂 😀 😁 😂 🤣 😅 😉 😍 🥰 😘 😇 🤗 🤔 😎 🥳 '
    '👍 👎 👌 🙏 👏 🤝 👋 💪 ✌️ 🫶 🤲 ☝️ '
    '❤️ 🧡 💛 💚 💙 💜 🌹 💐 🌸 ⭐ 🌟 🔥 🎉 🎁 🎂 🏆 🥇 '
    '😐 😕 😔 😢 😭 😞 😟 😳 😴 😮 😱 😡 🙄 🤒 🤕 🤧 🤢 '
    '✅ ❌ ❗ ❓ ⚠️ ⏰ 📅 📌 📚 📖 📝 ✏️ 🎒 🏫 💯 📞 📷 📄 '
    '🚗 🚌 🏠 🏥 💊 ☀️ 🌧️ ❄️ ⚽ 🏀 🎨 🎵 🍎 🍞 💧';

/// Puts [emoji] at the cursor, or at the end when the field was never used.
void insertEmoji(TextEditingController controller, String emoji, int max) {
  final text = controller.text, at = controller.selection;
  final start = at.isValid ? at.start : text.length;
  final next = text.replaceRange(start, at.isValid ? at.end : start, emoji);
  if (next.length > max) return;
  controller.value = TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: start + emoji.length),
  );
}

/// What backspace does: removes the selection, or the character before the
/// cursor, a whole emoji at a time.
void eraseBack(TextEditingController controller) {
  final text = controller.text, at = controller.selection;
  final end = at.isValid ? at.end : text.length;
  var start = at.isValid ? at.start : end;
  if (start == end) {
    start = text.substring(0, end).characters.skipLast(1).string.length;
  }
  controller.value = TextEditingValue(
    text: text.replaceRange(start, end, ''),
    selection: TextSelection.collapsed(offset: start),
  );
}

/// Takes the keyboard's place under the message field.
class EmojiPanel extends StatelessWidget {
  const EmojiPanel({super.key, required this.controller, required this.max});
  final TextEditingController controller;

  /// The longest message allowed.
  final int max;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 240,
    child: Stack(
      children: [
        GridView.extent(
          // The last row stays clear of the backspace button.
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 56),
          maxCrossAxisExtent: 48,
          children: [
            for (final emoji in _emojis.split(' '))
              InkResponse(
                onTap: () => insertEmoji(controller, emoji, max),
                child: Center(
                  child: Text(emoji, style: const TextStyle(fontSize: 26)),
                ),
              ),
          ],
        ),
        Positioned(
          right: 8,
          bottom: 4,
          child: IconButton.filledTonal(
            tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
            onPressed: () => eraseBack(controller),
            icon: const Icon(Icons.backspace_outlined, size: 20),
          ),
        ),
      ],
    ),
  );
}
