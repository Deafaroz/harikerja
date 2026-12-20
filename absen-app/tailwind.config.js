module.exports = {
  content: [
    "./pages/setup/employees.html",
    "./pages/setup/schedule.html",
    "./assets/js/pages/employees.js"
  ],
  theme: {
    extend: {
      fontFamily: {
        sans: ['Inter', 'sans-serif'],
        display: ['Chakra Petch', 'Inter', 'sans-serif'],
      },
      colors: {
        canvas: '#071A21',
        brand: {
          50: '#0F3B40',
          100: '#0F3B40',
          200: '#5CE1CF',
          500: '#5CE1CF',
          600: '#5CE1CF',
          700: '#8FF5E9',
          800: '#8FF5E9',
        }
      }
    }
  }
}
