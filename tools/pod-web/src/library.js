import { request, upload, emit, fail } from './bridge.js';
const catalog = async name => {
  const result = await request(`library/${name}`);
  if (result.success !== true || !Array.isArray(result.data)) throw new Error('invalidResponse');
  return result;
};
const image = row => ({ id: row.id, name: row.name || '', url: row.asset_url,
  ...(row.thumbnail_url ? { thumbnailUrl: row.thumbnail_url } : {}) });
let pendingUploads = 0;
export const adapters = {
  uploadImage: async ({ file }) => {
    pendingUploads++;
    emit('editor.uploading', { active: true });
    try { return await upload(file); }
    catch (error) { fail(error); throw error; }
    finally { emit('editor.uploading', { active: --pendingUploads > 0 }); }
  },
  assets: { list: ({ page, pageSize }) => request(`library/images?page=${page}&pageSize=${pageSize}`) },
  library: {
    colors: { list: async () => (await catalog('colors')).data },
    fonts: { list: async () => (await catalog('fonts')).data.map(font => ({
      family: font.name, category: '',
      variants: font.variants.map(file => `${file.weight}${file.style === 'italic' ? 'italic' : ''}`),
      files: font.variants.map(file => ({ ...file,
        style: file.style === 'italic' ? 'italic' : 'normal',
        variant: `${file.weight}${file.style === 'italic' ? 'italic' : ''}`, label: `${file.weight} ${file.style}` })),
    })) },
    shapes: { list: async ({ page, pageSize }) => {
      const result = await catalog(`shapes?page=${page}&pageSize=${pageSize}`);
      if (!result.pagination) throw new Error('invalidResponse');
      return { items: result.data.map(image), page: result.pagination.page,
        pageSize: result.pagination.limit || pageSize, total: result.pagination.total };
    } },
    clipart: { listCategories: async () => (await catalog('clipart-categories')).data.map(row => ({
      id: row.id, name: row.name, cliparts: row.cliparts.map(image),
    })) },
  },
};
