import { createClient } from 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm';
import { profileEditor } from './profile.js';

const accountUrl = 'https://velocear.pages.dev/account';
const callback = new URL(location.href);
const fragment = new URLSearchParams(callback.hash.slice(1));
const failure = callback.searchParams.get('error_code') || fragment.get('error_code')
  || callback.searchParams.get('error') || fragment.get('error');
const failureDetail = callback.searchParams.get('error_description') || fragment.get('error_description');
const callbackMessage = failure || failureDetail
  ? `Google sign-in didn't finish. ${failureDetail || 'Try again from this page.'}`
  : '';

const client = createClient(
  'https://dfwgwmksqvxhpbdxzteg.supabase.co',
  'sb_publishable_eqInA-7PBmCVBZjLtmlkQw_Lg1nJ96R',
);
const form = document.querySelector('#account-form');
const signOut = document.querySelector('#sign-out');
const status = document.querySelector('#account-status');
const library = document.querySelector('#synced-library');
const summary = document.querySelector('#sync-summary');
const playlists = document.querySelector('#sync-playlists');
const refreshLibrary = document.querySelector('#refresh-library');
const appPassword = document.querySelector('#app-password');
const passwordForm = document.querySelector('#app-password-form');
const passwordStatus = document.querySelector('#password-status');
const setProfileUser = profileEditor(client);
const google = document.querySelector('#google-sign-in');
const emailMode = document.querySelector('#email-mode');
const emailSubmit = document.querySelector('#email-submit');
const signupProfile = document.querySelector('#signup-profile');
const signupPhotoInput = document.querySelector('#signup-photo-input');
const signupAvatar = document.querySelector('#signup-avatar');
const settingsMenu = document.querySelector('#settings-menu');
const settingsTabs = [...settingsMenu.querySelectorAll('[data-settings]')];
const settingsViews = [...document.querySelectorAll('.settings-view')];
function showSettingsView(id) {
  for (const view of settingsViews) view.hidden = view.id !== id;
  for (const button of settingsTabs) {
    if (button.dataset.settings === id) button.setAttribute('aria-current', 'true');
    else button.removeAttribute('aria-current');
  }
}
for (const button of settingsTabs) {
  button.addEventListener('click', () => showSettingsView(button.dataset.settings));
}
let creating = false;
let userId;
let requestId = 0;
let signupAvatarData = null;

async function prepareSignupAvatar(file) {
  if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type) || file.size > 5_000_000) {
    throw new Error('Choose a JPG, PNG, or WebP under 5 MB.');
  }
  const image = await createImageBitmap(file);
  try {
    const side = Math.min(image.width, image.height);
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = 192;
    const context = canvas.getContext('2d');
    context.drawImage(image, (image.width - side) / 2, (image.height - side) / 2, side, side, 0, 0, 192, 192);
    const picture = canvas.toDataURL('image/jpeg', 0.8);
    if (picture.length > 96000) throw new Error('Choose a smaller picture.');
    return picture;
  } finally { image.close(); }
}

document.querySelector('#choose-signup-avatar').addEventListener('click', () => signupPhotoInput.click());
signupPhotoInput.addEventListener('change', async () => {
  const file = signupPhotoInput.files[0];
  if (!file) return;
  try {
    signupAvatarData = await prepareSignupAvatar(file);
    signupAvatar.src = signupAvatarData;
  } catch (error) {
    status.textContent = error.message || 'Could not open that picture.';
  } finally { signupPhotoInput.value = ''; }
});

async function loadLibrary() {
  if (!userId) return;
  const request = ++requestId;
  refreshLibrary.disabled = true;
  summary.textContent = 'Loading your library…';
  playlists.replaceChildren();
  try {
    const { data, error } = await client.from('account_sync')
      .select('data').eq('user_id', userId).maybeSingle();
    if (request !== requestId) return;
    if (error) throw error;
    if (!data) {
      summary.textContent = 'Sign in from Velocear’s app settings to sync your library here.';
      return;
    }
    const saved = Object.values(data.data.library?.availablePlaylists ?? {});
    const liked = Object.keys(data.data.library?.liked ?? {}).length;
    summary.textContent = `${saved.length} saved playlists · ${liked} liked tracks`;
    for (const playlist of saved) {
      const item = document.createElement('li');
      item.textContent = playlist.name;
      playlists.append(item);
    }
  } catch {
    if (request === requestId) summary.textContent = 'Could not load your library. Try refreshing.';
  } finally {
    if (request === requestId) refreshLibrary.disabled = false;
  }
}

refreshLibrary.addEventListener('click', loadLibrary);

emailMode.addEventListener('click', () => {
  creating = !creating;
  emailSubmit.textContent = creating ? 'Create account with email' : 'Sign in with email';
  signupProfile.hidden = !creating;
  emailMode.textContent = creating ? 'Already have an account? Sign in' : 'Create an account with email';
  form.elements.password.autocomplete = creating ? 'new-password' : 'current-password';
  status.textContent = '';
  form.elements.email.focus();
});

passwordForm.addEventListener('submit', async (event) => {
  event.preventDefault();
  if (!userId) return;
  const owner = userId;
  const submit = passwordForm.querySelector('button');
  submit.disabled = true;
  passwordStatus.textContent = '';
  try {
    const { error } = await client.auth.updateUser({
      password: passwordForm.elements.password.value,
    });
    if (userId !== owner) return;
    passwordStatus.textContent = error?.message ?? 'Password saved. Use your email and this password in the app.';
    passwordForm.reset();
  } catch {
    if (userId === owner) passwordStatus.textContent = 'Could not save your password. Try again.';
  } finally {
    submit.disabled = false;
  }
});

google.addEventListener('click', async () => {
  google.disabled = true;
  status.textContent = 'Opening Google…';
  try {
    const { data, error } = await client.auth.signInWithOAuth({
      provider: 'google',
      options: {
        redirectTo: accountUrl,
        queryParams: { prompt: 'select_account' },
        skipBrowserRedirect: true,
      },
    });
    if (error || !data.url) throw error ?? new Error('No sign-in URL returned.');
    location.assign(data.url);
  } catch {
    status.textContent = 'Could not open Google sign-in. Please try again.';
    google.disabled = false;
  }
});

window.addEventListener('pageshow', (event) => {
  if (event.persisted && !userId) {
    google.disabled = false;
    status.textContent = '';
  }
});

client.auth.onAuthStateChange((event, session) => {
  document.body.classList.toggle('account-signed-in', Boolean(session));
  document.querySelector('#account-title').textContent = session ? 'Account settings' : 'Sign in to Velocear';
  form.hidden = Boolean(session);
  signOut.hidden = !session;
  appPassword.hidden = !session?.user.app_metadata.providers?.includes('google');
  if (!session) {
    passwordForm.reset();
    passwordStatus.textContent = '';
  }
  if (session) {
    status.textContent = `Signed in as ${session.user.email}.`;
    setTimeout(async () => {
      try {
        const { data: existing, error: readError } = await client.from('account_profiles')
          .select('user_id').eq('user_id', session.user.id).maybeSingle();
        if (readError || existing || userId !== session.user.id) return;
        const metadata = session.user.user_metadata ?? {};
        const displayName = metadata.display_name || metadata.full_name || metadata.name || '';
        const avatar = metadata.avatar || metadata.avatar_url || null;
        if (!displayName && !avatar) return;
        await client.from('account_profiles').upsert({
          user_id: session.user.id,
          display_name: String(displayName).slice(0, 50),
          bio: '', location: '', website: '',
          avatar: typeof avatar === 'string' && avatar.startsWith('data:image/jpeg;base64,') ? avatar : null,
        });
      } catch { /* Profile can be completed later in settings. */ }
    }, 0);
  } else if (event === 'INITIAL_SESSION' || event === 'SIGNED_OUT') {
    status.textContent = event === 'INITIAL_SESSION' ? callbackMessage : '';
    google.disabled = false;
    if (event === 'INITIAL_SESSION' && callbackMessage) {
      for (const key of ['error', 'error_code', 'error_description']) {
        callback.searchParams.delete(key);
        fragment.delete(key);
      }
      callback.hash = fragment.toString();
      history.replaceState(null, '', callback);
    }
  }
  if (userId === session?.user.id) return;
  userId = session?.user.id;
  setProfileUser(userId);
  requestId++;
  settingsMenu.hidden = !userId;
  showSettingsView(userId ? 'profile-settings' : null);
  playlists.replaceChildren();
  summary.textContent = '';
  if (userId) setTimeout(loadLibrary, 0);
});

form.addEventListener('submit', async (event) => {
  event.preventDefault();
  const credentials = {
    email: form.elements.email.value.trim(),
    password: form.elements.password.value,
  };
  const buttons = [...form.querySelectorAll('button')];
  buttons.forEach((button) => { button.disabled = true; });
  try {
    const result = creating
      ? await client.auth.signUp({
          ...credentials,
          options: {
            emailRedirectTo: accountUrl,
            data: {
              display_name: form.elements.display_name.value.trim(),
              ...(signupAvatarData ? { avatar: signupAvatarData } : {}),
            },
          },
        })
      : await client.auth.signInWithPassword(credentials);
    if (result.error) {
      status.textContent = result.error.message;
    } else {
      if (creating && result.data.user) {
        const details = {
          user_id: result.data.user.id,
          display_name: form.elements.display_name.value.trim(),
          bio: '', location: '', website: '', avatar: signupAvatarData,
        };
        if (result.data.session) {
          const { error } = await client.from('account_profiles').upsert(details);
          if (error) status.textContent = 'Account created, but the profile could not be saved. You can finish it in Profile settings.';
        } else {
          // Profile RLS only allows the new user; keep details in auth metadata
          // until their email confirmation creates a signed-in session.
        }
      }
      form.reset();
      if (creating) {
        signupAvatarData = null;
        signupAvatar.src = '/person.svg';
      }
      if (!result.data.session && !status.textContent.startsWith('Account created,')) status.textContent = 'Check your email to confirm your account.';
    }
  } catch {
    status.textContent = 'Could not reach sign-in. Please try again.';
  } finally {
    buttons.forEach((button) => { button.disabled = false; });
  }
});

signOut.addEventListener('click', async () => {
  const { error } = await client.auth.signOut();
  if (error) status.textContent = error.message;
});
