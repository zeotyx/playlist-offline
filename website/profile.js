const fields = ['display_name', 'bio', 'location', 'website'];
const placeholder = '/person.svg';

async function avatarFrom(file) {
  if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type) || file.size > 5_000_000) {
    throw new Error('Choose a JPG, PNG, or WebP under 5 MB.');
  }
  const image = await createImageBitmap(file);
  try {
    const side = Math.min(image.width, image.height);
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = 192;
    const context = canvas.getContext('2d');
    context.fillStyle = '#211a29';
    context.fillRect(0, 0, 192, 192);
    context.drawImage(image, (image.width - side) / 2, (image.height - side) / 2, side, side, 0, 0, 192, 192);
    const result = canvas.toDataURL('image/jpeg', 0.8);
    if (!result.startsWith('data:image/jpeg;base64,') || result.length > 96000) {
      throw new Error('Choose a smaller picture.');
    }
    return result;
  } finally {
    image.close();
  }
}

export function profileEditor(client) {
  const form = document.querySelector('#profile-form');
  const controls = form.querySelector('fieldset');
  const preview = document.querySelector('#profile-avatar');
  const status = document.querySelector('#profile-status');
  let owner;
  let avatar = null;
  let generation = 0;
  const showAvatar = (value) => {
    avatar = value;
    preview.src = value ?? placeholder;
  };
  document.querySelector('#choose-avatar').addEventListener('click', () => form.elements.photo.click());

  form.elements.photo.addEventListener('change', async () => {
    const file = form.elements.photo.files[0];
    if (!file) return;
    const active = generation;
    controls.disabled = true;
    try {
      const picture = await avatarFrom(file);
      if (active === generation) {
        showAvatar(picture);
        status.textContent = 'Save profile to keep this picture.';
      }
    } catch (error) {
      if (active === generation) {
        status.textContent = error.name === 'Error' ? error.message : 'Could not open that picture.';
      }
    } finally {
      if (active === generation) {
        controls.disabled = false;
        form.elements.photo.value = '';
      }
    }
  });

  document.querySelector('#remove-avatar').addEventListener('click', () => {
    showAvatar(null);
    status.textContent = 'Save profile to remove the picture.';
  });

  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    if (!owner || controls.disabled) return;
    const active = generation;
    const details = Object.fromEntries(fields.map((key) => [key, form.elements[key].value.trim()]));
    if (details.website && !details.website.startsWith('https://')) {
      status.textContent = 'Enter a website address that begins with https://.';
      return;
    }
    controls.disabled = true;
    status.textContent = 'Saving profile…';
    try {
      const { error } = await client.from('account_profiles').upsert({ user_id: owner, ...details, avatar });
      if (error) throw error;
      if (active === generation) status.textContent = 'Profile saved.';
    } catch {
      if (active === generation) status.textContent = 'Could not save your profile. Try again.';
    } finally {
      if (active === generation) controls.disabled = false;
    }
  });

  return (userId) => {
    owner = userId;
    const active = ++generation;
    form.reset();
    showAvatar(null);
    controls.disabled = true;
    if (!owner) return;
    status.textContent = 'Loading profile…';
    setTimeout(async () => {
      if (active !== generation) return;
      try {
        const { data, error } = await client.from('account_profiles')
          .select('display_name,bio,location,website,avatar').eq('user_id', userId).maybeSingle();
        if (error) throw error;
        if (active !== generation) return;
        for (const key of fields) form.elements[key].value = data?.[key] ?? '';
        const { data: authData } = await client.auth.getUser();
        const metadata = authData.user?.user_metadata ?? {};
        if (!data && metadata.display_name) {
          form.elements.display_name.value = metadata.display_name;
          if (typeof metadata.avatar === 'string' && metadata.avatar.startsWith('data:image/jpeg;base64,')) {
            showAvatar(metadata.avatar);
          } else {
            showAvatar(null);
          }
        } else {
          showAvatar(data?.avatar ?? null);
        }
        status.textContent = '';
        controls.disabled = false;
      } catch {
        if (active === generation) status.textContent = 'Could not load your profile. Reload the page to retry.';
      }
    }, 0);
  };
}
