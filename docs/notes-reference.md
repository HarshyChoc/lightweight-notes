# Notes on macOS 26

This is a reference for implementation and visual testing. The observations come from the running Mac app in dark mode with an aggregate account selected. No note content, screenshots, or account data are included.

## Window and typography

The window measured 1,000 × 661 points. Coordinates below start at the upper left. Split widths come from accessibility. Other sizes and colors are visual estimates. Glass material changes with the desktop, appearance and focus.

| Area | Observed layout |
| --- | --- |
| Sidebar | 228 pt. Translucent panel inset 8 pt from top, bottom, and left. Traffic lights centered at x 26, 49, 72 and y 26. Add Folder and Folders icons centered at x 163 and 206. |
| Folders | Quick Notes and Shared sit above an account heading. The account contains an aggregate row, Notes, and nested folders. A row is 32 pt high with a disclosure at x 27, 18 pt icon at x 33, 13 pt label at x 56 and count aligned to x 210. Selection spans x 18–218 with rounded corners, amber text and icon, neutral count. |
| Notes list | 280 pt, starting at x 228. Folder title and count at x 248 in 13 pt bold and 11 pt secondary. A circular View Options menu is centered at x 482. |
| Sections | Relative-date groups precede older month groups. The first bold 15 pt heading starts at x 244, y 65. A fine divider follows at y 92. Later groups have extra vertical spacing. |
| Note row | The first selected row spans x 238–498 and y 102–170 with an 8 pt corner radius. The gutter holds supplementary icons. At x 263 there is a single bold 13 pt title, then a 12 pt time or date plus truncated preview. The third line in this aggregate view shows folder icon and folder name. |
| Editor | Starts at x 508 on an opaque background near #1E1E1E. The centered, muted 12 pt date sits at y 68. Clicking it switches between modified and created dates. A 20 pt bold title starts 24 pt inside the editor around y 87. Body text is about 13 pt with 17 pt line spacing. Bullet and list text start about 10 pt and 22 pt beyond the body margin. |

## Toolbar and focus

Toolbar controls run from y 8 to 44. Individual buttons are circles. Groups use a continuous pill with a faint outline. The editor has a separate compose button at x 535, a group spanning x 586–780 for format, checklist, table, media and Writing Tools, then a group for collaboration on the shared note, Share and More. The final button is a magnifying glass centered at x 973.

With the list focused, the selected row was mustard gold near #AA8924 with white text. Pressing Return put the insertion point in the editor. The list highlight then turned gray near #454545. The folder retained an amber accent. The insertion point was amber.

## Controls observed in the app

- The format popover starts with bold, italic, underline, strikethrough, highlight and a color selector. Below are five paragraph styles, three list styles and block quote.
- The Format menu adds checklist operations for one item or the entire list, reordering, table conversion, per-note background, font and alignment controls, indentation and math results.
- File includes note and folder creation, smart folders, import, Markdown and PDF export, sharing, pinning, locking, duplication and printing.
- View includes list and gallery, recent navigation, folder and count visibility, attachment controls, collaboration activity, zoom and collapsible sections.

## Interaction checks

Return to edit was tested directly. Additional mappings below come from [Apple’s Notes keyboard guide](https://support.apple.com/guide/notes/keyboard-shortcuts-and-gestures-apd46c25187e/mac).

| Keys | Actions in Notes |
| --- | --- |
| ⌘N, ⇧⌘N, ⌘D | Create note, create folder, duplicate |
| ⌘1, ⌘2, ⌘3 | List, gallery, attachments |
| ⌥⌘F, ⌘Return | Search all notes, move focus to the list |
| ⇧⌘A, ⌘K, ⌥⌘T | Attach, add link, insert table |
| ⇧⌘T, H, J, B, M with the same modifiers | Title, heading, subheading, body, monostyled |
| ⇧⌘7, ⇧⌘8, ⇧⌘9 | Bullets, dashes, numbers |
| ⇧⌘L, ⇧⌘U, ⌘' | Checklist, toggle checked state, quote |
| ⌘[ and ⌘], ⇧Return | Outdent and indent, soft line break |
| ⌃⌘↑ and ⌃⌘↓ | Move a list item |

The proposed overlay gesture shares modifiers with search and table insertion. Test those shortcuts and other apps’ ⌥⌘ combinations. Releasing a bare ⌥⌘ chord should switch the panel once, while including a third key should leave the overlay alone.
