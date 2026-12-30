// Audience measurement for the Remora website, never for the app.
//
// Audience mode sends no user, session, or device identifier and keeps nothing
// in cookies or browser storage. The privacy page and PRIVACY.md describe what
// is sent, so update them with any new event or property.
import { altertable } from '@altertable/altertable-js';

// The key is public. Local previews are skipped so they don't count as visits.
if (!['localhost', '127.0.0.1'].includes(location.hostname)) {
  altertable.init('pk_6f44227ba251bf8f3b538af0e01e250d645302e538d57aaf5d500d4d9e542bd4', { mode: 'audience' });
  // `init` has recorded this page view. Every page is a full load, so the only
  // later URL changes are jumps between headings, which are not page views.
  altertable.configure({ autoCapture: false });

  document.addEventListener('click', event => {
    const link = event.target.closest('a[href$=".dmg"]');
    if (!link) return;
    const version = link.pathname.match(/Remora-([\d.]+)\.dmg$/)?.[1] ?? null;
    altertable.track('download_clicked', { version });
  });
}
