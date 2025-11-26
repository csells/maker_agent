Create a modern, polished Flutter todo app with the following features and
requirements:

## Core Functionality

1. **Add Todos**
   - Text input field with placeholder text "What needs to be done?" - Support
   Enter key to submit (onSubmitted) - Clear input after adding - Auto-focus on
   the input field when the app opens - Validate that input is not empty or
   whitespace-only

2. **Toggle Completion**
   - Tap checkbox or the entire todo item to toggle - Completed items show
   strikethrough text - Completed items have reduced opacity (0.6) - Smooth
   animation when toggling

3. **Delete Todos**
   - Swipe left to reveal delete action (Dismissible widget) - Red background
   with white trash icon during swipe - Confirmation snackbar with "Undo" option
   after deletion

4. **Empty State**
   - When no todos exist, show a friendly message with an icon - Message: "No
   tasks yet! Add one above to get started." - Use a subtle illustration or icon
   (e.g., Icons.check_circle_outline)

## UI/UX Design

1. **Modern Aesthetic**
   - Use a gradient background (subtle, from light blue to light purple) -
   Rounded corners on all cards and containers (borderRadius: 16) - Soft shadows
   (elevation with blur) - Use Google Fonts: "Poppins" for headings, "Inter" for
   body text

2. **Color Scheme**
   - Primary: Deep indigo (#4F46E5) - Secondary: Soft purple (#8B5CF6) -
   Background: Off-white (#F8FAFC) - Surface: Pure white (#FFFFFF) - Completed
   items: Muted gray (#94A3B8) - Error/Delete: Warm red (#EF4444)

3. **App Bar**
   - Title: "My Tasks" with Poppins font, bold - Transparent/blurred background
   effect - Show count badge: "X tasks remaining"

4. **Input Section**
   - Floating card design pinned at top - TextField with rounded border -
   Animated add button (scale on tap) - Icon: outlined plus circle

5. **Todo List Items**
   - Card-based design with subtle shadow - Leading: Custom animated checkbox
   (not default) - Title text with proper typography - Subtle dividers between
   items - Staggered animation when list loads

6. **Responsive Design**
   - Max width of 600px for content on larger screens - Proper padding on all
   screen sizes - Safe area considerations

## Architecture

1. **File Structure**
   - lib/main.dart - App entry point - lib/models/todo.dart - Todo data model
   with id, title, isCompleted, createdAt - lib/screens/home_screen.dart - Main
   screen with list and input - lib/widgets/todo_input.dart - Input field widget
   - lib/widgets/todo_item.dart - Individual todo item widget -
   lib/widgets/empty_state.dart - Empty state widget - lib/theme/app_theme.dart
   - Theme configuration with colors and text styles

2. **State Management**
   - Use StatefulWidget with setState for simplicity - Store todos in a
   List<Todo> - Generate unique IDs using DateTime.now().millisecondsSinceEpoch

## Technical Requirements

1. **Dependencies** (add to pubspec.yaml)
   - google_fonts: ^6.1.0 (for custom typography)

2. **Best Practices**
   - Proper disposal of TextEditingController - Use const constructors where
   possible - Extract reusable widgets - Proper null safety - Follow
   Flutter/Dart style guidelines

3. **Animations**
   - AnimatedContainer for smooth transitions - AnimatedOpacity for completed
   items - Hero animation potential for future detail view

