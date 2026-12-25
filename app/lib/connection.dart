part of 'studio.dart';

extension _Connection on _Studio {
  void connect({String initial = ''}) {
    String text = '', problem = '';
    StudioCode? code;
    DirectSession? active;
    void parse(String value) {
      text = value.trim();
      code = null;
      problem = '';
      if (text.isEmpty) return;
      try {
        code = StudioCode.parse(text);
        if (!code!.expires.isAfter(DateTime.now())) {
          code = null;
          problem = 'This code expired. Issue a new one in Iris.';
        }
      } on FormatException catch (e) {
        problem = e.message;
      }
    }

    void readFile(String value) {
      parse(value);
      if (code == null) {
        text = '';
        if (value.trim().isEmpty || !value.startsWith('IRS1.')) {
          problem = 'Cannot read this code. Use Open .pair file to choose a valid file.';
        }
      }
    }

    if (initial.isNotEmpty) readFile(initial);
    panel(
      'Connect to server',
      (w, h) => scroll(
        stack([
          group('Direct connection', flush: true),
          hint(
            'Run this command on a Bukkit server with the folder name of your pack.',
          ),
          label(
            '/iris studio editor pack=overworld',
            mono: true,
            selectable: true,
            wrap: true,
          ),
          hint(
            'Click the message in game to copy the code, or open the .pair file named by the console. The code works once for ten minutes.',
          ),
          hint(
            'Add pregen=true to pause or cancel pregeneration, or apply=true in the server console to send reviewed changes.',
          ),
          hint(
            'A server on another computer needs an HTTPS address in studio.editor.advertisedUrl.',
          ),
          if (active == null) ...[
            TextInput(
              label: 'Studio code',
              value: text,
              type: TextInputType.password,
              disabled: busy,
              onChanged: (s) => setState(() => parse(s)),
              error: problem.isEmpty ? null : problem,
            ),
            bar([
              if (host.openDesktop case final open?)
                action('Open Studio desktop', busy ? null : open),
              action(
                'Open .pair file',
                busy
                    ? null
                    : () => run(() async {
                        final view = dialog;
                        final bytes = await host.pick('pair');
                        if (mounted && dialog == view && bytes != null) {
                          setState(
                            () => readFile(
                              bytes.length > 4098
                                  ? ''
                                  : utf8.decode(bytes, allowMalformed: true),
                            ),
                          );
                        }
                      }),
              ),
            ]),
          ],
          if (code != null || active != null) ...[
            rule(),
            label(
              'Pack   ${active?.key ?? code!.pack}',
              bold: true,
              wrap: true,
            ),
            label(
              '${active?.address ?? code!.address}',
              mono: true,
              wrap: true,
            ),
            if (code != null)
              label(
                code!.fingerprint,
                mono: true,
                muted: true,
                size: 11,
                wrap: true,
              ),
            label(active?.access ?? code!.access),
            hint(
              (active?.canApply ?? code!.writable)
                  ? 'Only connect to a trusted server. Your edits stay local until you review and apply them.'
                  : 'Only connect to a trusted server. Closing the project forgets the connection.',
            ),
          ],
          bar([
            action(
              busy
                  ? 'Connecting…'
                  : active == null
                  ? 'Open server draft'
                  : 'Retry snapshot',
              busy || code == null && active == null
                  ? null
                  : () => run(() async {
                      final view = dialog;
                      sketches.prepare();
                      active ??= await code!.exchange(host.direct, host.readArchive);
                      text = '';
                      code = null;
                      if (!mounted || dialog != view) return;
                      final copy = await active!.fetch();
                      await preparePack(copy.source);
                      if (!mounted || dialog != view) return;
                      closePanel();
                      setState(() {
                        load(copy.source);
                        session = active;
                        serverCopy = copy;
                      });
                    }),
              primary: true,
            ),
            action('Cancel', closePanel),
          ]),
        ]),
        h,
      ),
    );
  }
}
