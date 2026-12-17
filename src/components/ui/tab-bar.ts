import { createContext, useContext } from 'react';

/** Lets a tab screen tuck the tab bar away, e.g. while reading. */
export const HideTabBarContext = createContext<(hidden: boolean) => void>(() => {});

export const useHideTabBar = () => useContext(HideTabBarContext);
