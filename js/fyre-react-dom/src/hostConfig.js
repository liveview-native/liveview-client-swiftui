import Reconciler from 'react-reconciler';
import { DefaultEventPriority } from 'react-reconciler/constants.js';
import { createFyreHostConfig } from './vmlProps.js';

export * from './vmlProps.js';

export const fyreHostConfig = createFyreHostConfig({
  defaultEventPriority: DefaultEventPriority,
});

export const fyreReconciler = Reconciler(fyreHostConfig);
